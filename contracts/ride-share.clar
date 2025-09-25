;; Decentralized Ride-Sharing Platform Smart Contract
;; A comprehensive peer-to-peer ride-sharing system with transparent pricing,
;; reputation management, and decentralized governance

;; =====================================
;; CONSTANTS AND ERROR CODES
;; =====================================

(define-constant CONTRACT-OWNER tx-sender)
(define-constant PLATFORM-FEE u5) ;; 5% platform fee

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-PARAMETERS (err u101))
(define-constant ERR-USER-NOT-FOUND (err u102))
(define-constant ERR-RIDE-NOT-FOUND (err u103))
(define-constant ERR-RIDE-ALREADY-ACCEPTED (err u104))
(define-constant ERR-INSUFFICIENT-BALANCE (err u105))
(define-constant ERR-RIDE-NOT-ACTIVE (err u106))
(define-constant ERR-UNAUTHORIZED-ACCESS (err u107))
(define-constant ERR-ALREADY-REGISTERED (err u108))
(define-constant ERR-INVALID-RATING (err u109))
(define-constant ERR-RIDE-ALREADY-COMPLETED (err u110))
(define-constant ERR-DRIVER-NOT-AVAILABLE (err u111))
(define-constant ERR-INSUFFICIENT-PAYMENT (err u112))

;; Ride status constants
(define-constant RIDE-REQUESTED u0)
(define-constant RIDE-ACCEPTED u1)
(define-constant RIDE-IN-PROGRESS u2)
(define-constant RIDE-COMPLETED u3)
(define-constant RIDE-CANCELLED u4)

;; User types
(define-constant USER-RIDER u0)
(define-constant USER-DRIVER u1)
(define-constant USER-BOTH u2)

;; =====================================
;; DATA STRUCTURES
;; =====================================

;; User profile structure
(define-map users
  { user-address: principal }
  {
    user-type: uint,
    name: (string-ascii 50),
    phone: (string-ascii 20),
    email: (string-ascii 100),
    verification-status: bool,
    rating: uint,
    total-rides: uint,
    total-earnings: uint,
    registration-block: uint,
    is-active: bool
  }
)

;; Driver-specific information
(define-map drivers
  { driver-address: principal }
  {
    vehicle-make: (string-ascii 30),
    vehicle-model: (string-ascii 30),
    vehicle-year: uint,
    license-plate: (string-ascii 15),
    current-location-lat: int,
    current-location-lng: int,
    is-available: bool,
    base-rate: uint,
    completed-rides: uint,
    driver-rating: uint
  }
)

;; Ride request structure
(define-map rides
  { ride-id: uint }
  {
    rider-address: principal,
    driver-address: (optional principal),
    pickup-lat: int,
    pickup-lng: int,
    destination-lat: int,
    destination-lng: int,
    pickup-address: (string-ascii 200),
    destination-address: (string-ascii 200),
    fare-amount: uint,
    status: uint,
    request-time: uint,
    accepted-time: (optional uint),
    start-time: (optional uint),
    completion-time: (optional uint),
    rider-rating: (optional uint),
    driver-rating: (optional uint),
    payment-status: bool,
    distance: uint,
    duration: uint
  }
)

;; Payment escrow for rides
(define-map ride-payments
  { ride-id: uint }
  {
    rider-address: principal,
    driver-address: (optional principal),
    escrow-amount: uint,
    payment-released: bool,
    platform-fee: uint
  }
)

;; Driver availability tracking
(define-map driver-availability
  { driver-address: principal }
  {
    is-online: bool,
    current-lat: int,
    current-lng: int,
    last-update: uint,
    service-radius: uint
  }
)

;; Rating and review system
(define-map ratings
  { ride-id: uint, rater: principal }
  {
    rating: uint,
    review: (string-ascii 500),
    timestamp: uint
  }
)

;; Global platform statistics
(define-data-var next-ride-id uint u1)
(define-data-var total-rides uint u0)
(define-data-var total-drivers uint u0)
(define-data-var total-riders uint u0)
(define-data-var platform-revenue uint u0)

;; Platform configuration
(define-data-var base-fare uint u1000000) ;; 1 STX base fare
(define-data-var per-km-rate uint u100000) ;; 0.1 STX per km
(define-data-var surge-multiplier uint u100) ;; 1.0x (100 = 1.0)
(define-data-var max-ride-distance uint u50000) ;; 50km in meters

;; =====================================
;; USER REGISTRATION AND MANAGEMENT
;; =====================================

;; Register a new user (rider, driver, or both)
(define-public (register-user (user-type uint) (name (string-ascii 50)) 
                             (phone (string-ascii 20)) (email (string-ascii 100)))
  (let ((existing-user (map-get? users { user-address: tx-sender })))
    (asserts! (is-none existing-user) ERR-ALREADY-REGISTERED)
    (asserts! (or (is-eq user-type USER-RIDER) 
                  (is-eq user-type USER-DRIVER) 
                  (is-eq user-type USER-BOTH)) ERR-INVALID-PARAMETERS)
    
    (map-set users { user-address: tx-sender }
      {
        user-type: user-type,
        name: name,
        phone: phone,
        email: email,
        verification-status: false,
        rating: u500, ;; Start with 5.0 rating (500 = 5.0)
        total-rides: u0,
        total-earnings: u0,
        registration-block: block-height,
        is-active: true
      }
    )
    
    ;; Update counters based on user type
    (if (or (is-eq user-type USER-DRIVER) (is-eq user-type USER-BOTH))
      (var-set total-drivers (+ (var-get total-drivers) u1))
      true
    )
    (if (or (is-eq user-type USER-RIDER) (is-eq user-type USER-BOTH))
      (var-set total-riders (+ (var-get total-riders) u1))
      true
    )
    
    (ok true)
  )
)

;; Register driver-specific information
(define-public (register-driver-info (vehicle-make (string-ascii 30)) 
                                   (vehicle-model (string-ascii 30))
                                   (vehicle-year uint) (license-plate (string-ascii 15))
                                   (base-rate uint))
  (let ((user (unwrap! (map-get? users { user-address: tx-sender }) ERR-USER-NOT-FOUND)))
    (asserts! (or (is-eq (get user-type user) USER-DRIVER) 
                  (is-eq (get user-type user) USER-BOTH)) ERR-NOT-AUTHORIZED)
    (asserts! (> vehicle-year u1980) ERR-INVALID-PARAMETERS)
    (asserts! (> base-rate u0) ERR-INVALID-PARAMETERS)
    
    (map-set drivers { driver-address: tx-sender }
      {
        vehicle-make: vehicle-make,
        vehicle-model: vehicle-model,
        vehicle-year: vehicle-year,
        license-plate: license-plate,
        current-location-lat: 0,
        current-location-lng: 0,
        is-available: false,
        base-rate: base-rate,
        completed-rides: u0,
        driver-rating: u500
      }
    )
    
    (ok true)
  )
)

;; Update driver availability and location
(define-public (update-driver-availability (is-online bool) (lat int) (lng int) (service-radius uint))
  (let ((user (unwrap! (map-get? users { user-address: tx-sender }) ERR-USER-NOT-FOUND))
        (driver (unwrap! (map-get? drivers { driver-address: tx-sender }) ERR-USER-NOT-FOUND)))
    (asserts! (or (is-eq (get user-type user) USER-DRIVER) 
                  (is-eq (get user-type user) USER-BOTH)) ERR-NOT-AUTHORIZED)
    
    ;; Update driver info
    (map-set drivers { driver-address: tx-sender }
      (merge driver {
        current-location-lat: lat,
        current-location-lng: lng,
        is-available: is-online
      })
    )
    
    ;; Update availability tracking
    (map-set driver-availability { driver-address: tx-sender }
      {
        is-online: is-online,
        current-lat: lat,
        current-lng: lng,
        last-update: block-height,
        service-radius: service-radius
      }
    )
    
    (ok true)
  )
)

;; =====================================
;; RIDE MANAGEMENT
;; =====================================

;; Request a new ride
(define-public (request-ride (pickup-lat int) (pickup-lng int) 
                           (destination-lat int) (destination-lng int)
                           (pickup-address (string-ascii 200)) 
                           (destination-address (string-ascii 200))
                           (estimated-distance uint))
  (let ((user (unwrap! (map-get? users { user-address: tx-sender }) ERR-USER-NOT-FOUND))
        (ride-id (var-get next-ride-id))
        (base-fare (var-get base-fare))
        (per-km (var-get per-km-rate))
        (surge (var-get surge-multiplier))
        (fare-amount (calculate-fare estimated-distance)))
    
    (asserts! (or (is-eq (get user-type user) USER-RIDER) 
                  (is-eq (get user-type user) USER-BOTH)) ERR-NOT-AUTHORIZED)
    (asserts! (> estimated-distance u0) ERR-INVALID-PARAMETERS)
    (asserts! (<= estimated-distance (var-get max-ride-distance)) ERR-INVALID-PARAMETERS)
    
    ;; Check payment capability (simplified - in real implementation would check STX balance)
    (asserts! (>= fare-amount u100000) ERR-INSUFFICIENT-PAYMENT)
    
    ;; Create ride record
    (map-set rides { ride-id: ride-id }
      {
        rider-address: tx-sender,
        driver-address: none,
        pickup-lat: pickup-lat,
        pickup-lng: pickup-lng,
        destination-lat: destination-lat,
        destination-lng: destination-lng,
        pickup-address: pickup-address,
        destination-address: destination-address,
        fare-amount: fare-amount,
        status: RIDE-REQUESTED,
        request-time: block-height,
        accepted-time: none,
        start-time: none,
        completion-time: none,
        rider-rating: none,
        driver-rating: none,
        payment-status: false,
        distance: estimated-distance,
        duration: u0
      }
    )
    
    ;; Create payment escrow
    (map-set ride-payments { ride-id: ride-id }
      {
        rider-address: tx-sender,
        driver-address: none,
        escrow-amount: fare-amount,
        payment-released: false,
        platform-fee: (/ (* fare-amount PLATFORM-FEE) u100)
      }
    )
    
    ;; Update counters
    (var-set next-ride-id (+ ride-id u1))
    (var-set total-rides (+ (var-get total-rides) u1))
    
    (ok ride-id)
  )
)

;; Driver accepts a ride request
(define-public (accept-ride (ride-id uint))
  (let ((user (unwrap! (map-get? users { user-address: tx-sender }) ERR-USER-NOT-FOUND))
        (driver (unwrap! (map-get? drivers { driver-address: tx-sender }) ERR-USER-NOT-FOUND))
        (ride (unwrap! (map-get? rides { ride-id: ride-id }) ERR-RIDE-NOT-FOUND))
        (payment (unwrap! (map-get? ride-payments { ride-id: ride-id }) ERR-RIDE-NOT-FOUND)))
    
    (asserts! (or (is-eq (get user-type user) USER-DRIVER) 
                  (is-eq (get user-type user) USER-BOTH)) ERR-NOT-AUTHORIZED)
    (asserts! (get is-available driver) ERR-DRIVER-NOT-AVAILABLE)
    (asserts! (is-eq (get status ride) RIDE-REQUESTED) ERR-RIDE-ALREADY-ACCEPTED)
    (asserts! (is-none (get driver-address ride)) ERR-RIDE-ALREADY-ACCEPTED)
    
    ;; Update ride with driver info
    (map-set rides { ride-id: ride-id }
      (merge ride {
        driver-address: (some tx-sender),
        status: RIDE-ACCEPTED,
        accepted-time: (some block-height)
      })
    )
    
    ;; Update payment info
    (map-set ride-payments { ride-id: ride-id }
      (merge payment {
        driver-address: (some tx-sender)
      })
    )
    
    ;; Set driver as unavailable
    (map-set drivers { driver-address: tx-sender }
      (merge driver { is-available: false })
    )
    
    (ok true)
  )
)

;; Start the ride (driver confirms pickup)
(define-public (start-ride (ride-id uint))
  (let ((ride (unwrap! (map-get? rides { ride-id: ride-id }) ERR-RIDE-NOT-FOUND))
        (user (unwrap! (map-get? users { user-address: tx-sender }) ERR-USER-NOT-FOUND)))
    
    (asserts! (is-eq (get status ride) RIDE-ACCEPTED) ERR-RIDE-NOT-ACTIVE)
    (asserts! (is-eq (some tx-sender) (get driver-address ride)) ERR-UNAUTHORIZED-ACCESS)
    
    ;; Update ride status
    (map-set rides { ride-id: ride-id }
      (merge ride {
        status: RIDE-IN-PROGRESS,
        start-time: (some block-height)
      })
    )
    
    (ok true)
  )
)

;; Complete the ride
(define-public (complete-ride (ride-id uint) (actual-duration uint))
  (let ((ride (unwrap! (map-get? rides { ride-id: ride-id }) ERR-RIDE-NOT-FOUND))
        (payment (unwrap! (map-get? ride-payments { ride-id: ride-id }) ERR-RIDE-NOT-FOUND))
        (driver (unwrap! (map-get? drivers { driver-address: tx-sender }) ERR-USER-NOT-FOUND)))
    
    (asserts! (is-eq (get status ride) RIDE-IN-PROGRESS) ERR-RIDE-NOT-ACTIVE)
    (asserts! (is-eq (some tx-sender) (get driver-address ride)) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (> actual-duration u0) ERR-INVALID-PARAMETERS)
    
    ;; Update ride completion
    (map-set rides { ride-id: ride-id }
      (merge ride {
        status: RIDE-COMPLETED,
        completion-time: (some block-height),
        duration: actual-duration
      })
    )
    
    ;; Process payment (simplified - in real implementation would transfer STX)
    (map-set ride-payments { ride-id: ride-id }
      (merge payment { payment-released: true })
    )
    
    ;; Update driver stats
    (map-set drivers { driver-address: tx-sender }
      (merge driver {
        is-available: true,
        completed-rides: (+ (get completed-rides driver) u1)
      })
    )
    
    ;; Update platform revenue
    (var-set platform-revenue 
      (+ (var-get platform-revenue) (get platform-fee payment)))
    
    (ok true)
  )
)

;; Cancel a ride
(define-public (cancel-ride (ride-id uint))
  (let ((ride (unwrap! (map-get? rides { ride-id: ride-id }) ERR-RIDE-NOT-FOUND)))
    
    ;; Only rider or driver can cancel
    (asserts! (or (is-eq tx-sender (get rider-address ride))
                  (is-eq (some tx-sender) (get driver-address ride))) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (not (is-eq (get status ride) RIDE-COMPLETED)) ERR-RIDE-ALREADY-COMPLETED)
    
    ;; Update ride status
    (map-set rides { ride-id: ride-id }
      (merge ride { status: RIDE-CANCELLED })
    )
    
    ;; Make driver available again if assigned
    (match (get driver-address ride)
      driver-addr (let ((driver (unwrap! (map-get? drivers { driver-address: driver-addr }) ERR-USER-NOT-FOUND)))
                    (map-set drivers { driver-address: driver-addr }
                      (merge driver { is-available: true }))
                    (ok true))
      (ok true)
    )
  )
)

;; =====================================
;; RATING AND REVIEW SYSTEM
;; =====================================

;; Submit rating for completed ride
(define-public (submit-rating (ride-id uint) (rating uint) (review (string-ascii 500)))
  (let ((ride (unwrap! (map-get? rides { ride-id: ride-id }) ERR-RIDE-NOT-FOUND)))
    
    (asserts! (is-eq (get status ride) RIDE-COMPLETED) ERR-RIDE-NOT-ACTIVE)
    (asserts! (and (>= rating u1) (<= rating u5)) ERR-INVALID-RATING)
    (asserts! (or (is-eq tx-sender (get rider-address ride))
                  (is-eq (some tx-sender) (get driver-address ride))) ERR-UNAUTHORIZED-ACCESS)
    
    ;; Store rating
    (map-set ratings { ride-id: ride-id, rater: tx-sender }
      {
        rating: (* rating u100), ;; Convert to 100-based system
        review: review,
        timestamp: block-height
      }
    )
    
    ;; Update ride with rating
    (if (is-eq tx-sender (get rider-address ride))
      ;; Rider rating driver
      (map-set rides { ride-id: ride-id }
        (merge ride { driver-rating: (some (* rating u100)) }))
      ;; Driver rating rider
      (map-set rides { ride-id: ride-id }
        (merge ride { rider-rating: (some (* rating u100)) }))
    )
    
    (ok true)
  )
)

;; =====================================
;; HELPER FUNCTIONS
;; =====================================

;; Calculate ride fare based on distance and surge pricing
(define-private (calculate-fare (distance uint))
  (let ((base (var-get base-fare))
        (per-km (var-get per-km-rate))
        (surge (var-get surge-multiplier))
        (distance-km (/ distance u1000))
        (base-fare (+ base (* distance-km per-km))))
    (/ (* base-fare surge) u100)
  )
)

;; =====================================
;; READ-ONLY FUNCTIONS
;; =====================================

;; Get user profile
(define-read-only (get-user (user-address principal))
  (map-get? users { user-address: user-address })
)

;; Get driver information
(define-read-only (get-driver (driver-address principal))
  (map-get? drivers { driver-address: driver-address })
)

;; Get ride details
(define-read-only (get-ride (ride-id uint))
  (map-get? rides { ride-id: ride-id })
)

;; Get ride payment info
(define-read-only (get-ride-payment (ride-id uint))
  (map-get? ride-payments { ride-id: ride-id })
)

;; Get driver availability
(define-read-only (get-driver-availability (driver-address principal))
  (map-get? driver-availability { driver-address: driver-address })
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-rides: (var-get total-rides),
    total-drivers: (var-get total-drivers),
    total-riders: (var-get total-riders),
    platform-revenue: (var-get platform-revenue),
    next-ride-id: (var-get next-ride-id)
  }
)

;; Get pricing configuration
(define-read-only (get-pricing-config)
  {
    base-fare: (var-get base-fare),
    per-km-rate: (var-get per-km-rate),
    surge-multiplier: (var-get surge-multiplier),
    platform-fee: PLATFORM-FEE
  }
)

;; Calculate fare estimate
(define-read-only (estimate-fare (distance uint))
  (calculate-fare distance)
)

;; Get rating for a ride
(define-read-only (get-rating (ride-id uint) (rater principal))
  (map-get? ratings { ride-id: ride-id, rater: rater })
)

;; =====================================
;; ADMIN FUNCTIONS
;; =====================================

;; Update platform configuration (admin only)
(define-public (update-pricing (base-fare uint) (per-km-rate uint) (surge-multiplier uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> base-fare u0) ERR-INVALID-PARAMETERS)
    (asserts! (> per-km-rate u0) ERR-INVALID-PARAMETERS)
    (asserts! (> surge-multiplier u0) ERR-INVALID-PARAMETERS)
    
    (var-set base-fare base-fare)
    (var-set per-km-rate per-km-rate)
    (var-set surge-multiplier surge-multiplier)
    
    (ok true)
  )
)

;; Verify user (admin function)
(define-public (verify-user (user-address principal))
  (let ((user (unwrap! (map-get? users { user-address: user-address }) ERR-USER-NOT-FOUND)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    (map-set users { user-address: user-address }
      (merge user { verification-status: true }))
    
    (ok true)
  )
)