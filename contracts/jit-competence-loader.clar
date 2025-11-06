;; JIT Competence Loader
;; Prefetches knowledge 30 seconds before you speak
;; Provides just-in-time knowledge loading capabilities with caching

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-invalid-knowledge (err u201))
(define-constant err-prefetch-window-expired (err u202))
(define-constant err-cache-full (err u203))
(define-constant err-knowledge-not-found (err u204))
(define-constant err-invalid-priority (err u205))
(define-constant err-user-not-registered (err u206))

;; Prefetch window in blocks (approximately 30 seconds)
(define-constant prefetch-window u5)
(define-constant max-cache-size u20)
(define-constant knowledge-expiry-blocks u100)

;; Data Variables
(define-data-var total-knowledge-loaded uint u0)
(define-data-var total-cache-hits uint u0)
(define-data-var total-cache-misses uint u0)
(define-data-var registered-users uint u0)

;; Data Maps

;; Track user knowledge cache
(define-map user-knowledge-cache
  {user: principal, knowledge-id: uint}
  {
    knowledge-topic: (string-ascii 100),
    prefetch-time: uint,
    expiry-time: uint,
    priority: uint,
    is-active: bool
  }
)

;; Track user cache stats
(define-map user-cache-stats
  principal
  {
    cache-size: uint,
    total-loads: uint,
    cache-hits: uint,
    cache-misses: uint,
    last-load-time: uint
  }
)

;; Knowledge registry
(define-map knowledge-registry
  uint
  {
    topic: (string-ascii 100),
    complexity: uint,
    load-time-required: uint,
    usage-count: uint,
    effectiveness: uint
  }
)

;; User prefetch schedule
(define-map user-schedule
  {user: principal, slot: uint}
  {
    scheduled-knowledge-id: uint,
    scheduled-time: uint,
    is-loaded: bool
  }
)

;; User registration
(define-map registered-user
  principal
  {
    registration-time: uint,
    total-sessions: uint,
    is-active: bool
  }
)

;; Initialize sample knowledge entries
(map-set knowledge-registry u1 {
  topic: "blockchain-fundamentals",
  complexity: u5,
  load-time-required: u3,
  usage-count: u0,
  effectiveness: u85
})

(map-set knowledge-registry u2 {
  topic: "smart-contract-patterns",
  complexity: u7,
  load-time-required: u5,
  usage-count: u0,
  effectiveness: u90
})

(map-set knowledge-registry u3 {
  topic: "agile-methodologies",
  complexity: u4,
  load-time-required: u2,
  usage-count: u0,
  effectiveness: u80
})

;; Read-only functions

;; Get user cache statistics
(define-read-only (get-user-cache-stats (user principal))
  (ok (default-to
    {cache-size: u0, total-loads: u0, cache-hits: u0, cache-misses: u0, last-load-time: u0}
    (map-get? user-cache-stats user)
  ))
)

;; Get knowledge from cache
(define-read-only (get-cached-knowledge (user principal) (knowledge-id uint))
  (ok (map-get? user-knowledge-cache {user: user, knowledge-id: knowledge-id}))
)

;; Get knowledge info from registry
(define-read-only (get-knowledge-info (knowledge-id uint))
  (ok (map-get? knowledge-registry knowledge-id))
)

;; Get user schedule
(define-read-only (get-user-schedule (user principal) (slot uint))
  (ok (map-get? user-schedule {user: user, slot: slot}))
)

;; Check if knowledge is expired
(define-read-only (is-knowledge-expired (user principal) (knowledge-id uint))
  (let
    (
      (cached-knowledge (map-get? user-knowledge-cache {user: user, knowledge-id: knowledge-id}))
      (current-time stacks-block-height)
    )
    (match cached-knowledge
      entry (ok (>= current-time (get expiry-time entry)))
      (ok true)
    )
  )
)

;; Get global stats
(define-read-only (get-global-stats)
  (ok {
    total-knowledge-loaded: (var-get total-knowledge-loaded),
    total-cache-hits: (var-get total-cache-hits),
    total-cache-misses: (var-get total-cache-misses),
    registered-users: (var-get registered-users)
  })
)

;; Calculate cache efficiency
(define-read-only (get-cache-efficiency (user principal))
  (let
    (
      (stats (default-to
        {cache-size: u0, total-loads: u0, cache-hits: u0, cache-misses: u0, last-load-time: u0}
        (map-get? user-cache-stats user)
      ))
      (hits (get cache-hits stats))
      (total (get total-loads stats))
    )
    (if (> total u0)
      (ok (/ (* hits u100) total))
      (ok u0)
    )
  )
)

;; Check if user is registered
(define-read-only (is-user-registered (user principal))
  (ok (is-some (map-get? registered-user user)))
)

;; Public functions

;; Register user
(define-public (register-user)
  (let
    (
      (current-time stacks-block-height)
    )
    (map-set registered-user tx-sender {
      registration-time: current-time,
      total-sessions: u0,
      is-active: true
    })
    
    (map-set user-cache-stats tx-sender {
      cache-size: u0,
      total-loads: u0,
      cache-hits: u0,
      cache-misses: u0,
      last-load-time: u0
    })
    
    (var-set registered-users (+ (var-get registered-users) u1))
    (ok true)
  )
)

;; Prefetch knowledge
(define-public (prefetch-knowledge (knowledge-id uint) (priority uint))
  (let
    (
      (user tx-sender)
      (current-time stacks-block-height)
      (knowledge-data (map-get? knowledge-registry knowledge-id))
      (user-stats (default-to
        {cache-size: u0, total-loads: u0, cache-hits: u0, cache-misses: u0, last-load-time: u0}
        (map-get? user-cache-stats user)
      ))
      (cache-size (get cache-size user-stats))
    )
    ;; Validate user is registered
    (asserts! (is-some (map-get? registered-user user)) err-user-not-registered)
    
    ;; Validate knowledge exists
    (asserts! (is-some knowledge-data) err-invalid-knowledge)
    
    ;; Check cache size
    (asserts! (< cache-size max-cache-size) err-cache-full)
    
    ;; Validate priority
    (asserts! (<= priority u10) err-invalid-priority)
    
    ;; Add to cache
    (map-set user-knowledge-cache {user: user, knowledge-id: knowledge-id} {
      knowledge-topic: (get topic (unwrap-panic knowledge-data)),
      prefetch-time: current-time,
      expiry-time: (+ current-time knowledge-expiry-blocks),
      priority: priority,
      is-active: true
    })
    
    ;; Update user stats
    (map-set user-cache-stats user {
      cache-size: (+ cache-size u1),
      total-loads: (+ (get total-loads user-stats) u1),
      cache-hits: (get cache-hits user-stats),
      cache-misses: (get cache-misses user-stats),
      last-load-time: current-time
    })
    
    ;; Update knowledge registry
    (map-set knowledge-registry knowledge-id {
      topic: (get topic (unwrap-panic knowledge-data)),
      complexity: (get complexity (unwrap-panic knowledge-data)),
      load-time-required: (get load-time-required (unwrap-panic knowledge-data)),
      usage-count: (+ (get usage-count (unwrap-panic knowledge-data)) u1),
      effectiveness: (get effectiveness (unwrap-panic knowledge-data))
    })
    
    ;; Update global counter
    (var-set total-knowledge-loaded (+ (var-get total-knowledge-loaded) u1))
    
    (ok true)
  )
)

;; Load knowledge (checks cache first)
(define-public (load-knowledge (knowledge-id uint))
  (let
    (
      (user tx-sender)
      (current-time stacks-block-height)
      (cached-knowledge (map-get? user-knowledge-cache {user: user, knowledge-id: knowledge-id}))
      (user-stats (default-to
        {cache-size: u0, total-loads: u0, cache-hits: u0, cache-misses: u0, last-load-time: u0}
        (map-get? user-cache-stats user)
      ))
    )
    (match cached-knowledge
      entry
      (if (and (get is-active entry) (< current-time (get expiry-time entry)))
        ;; Cache hit
        (begin
          (map-set user-cache-stats user {
            cache-size: (get cache-size user-stats),
            total-loads: (+ (get total-loads user-stats) u1),
            cache-hits: (+ (get cache-hits user-stats) u1),
            cache-misses: (get cache-misses user-stats),
            last-load-time: current-time
          })
          (var-set total-cache-hits (+ (var-get total-cache-hits) u1))
          (ok true)
        )
        ;; Cache miss (expired)
        (begin
          (map-set user-cache-stats user {
            cache-size: (get cache-size user-stats),
            total-loads: (+ (get total-loads user-stats) u1),
            cache-hits: (get cache-hits user-stats),
            cache-misses: (+ (get cache-misses user-stats) u1),
            last-load-time: current-time
          })
          (var-set total-cache-misses (+ (var-get total-cache-misses) u1))
          (err err-prefetch-window-expired)
        )
      )
      ;; Cache miss (not found)
      (begin
        (map-set user-cache-stats user {
          cache-size: (get cache-size user-stats),
          total-loads: (+ (get total-loads user-stats) u1),
          cache-hits: (get cache-hits user-stats),
          cache-misses: (+ (get cache-misses user-stats) u1),
          last-load-time: current-time
        })
        (var-set total-cache-misses (+ (var-get total-cache-misses) u1))
        (err err-knowledge-not-found)
      )
    )
  )
)

;; Clear expired knowledge from cache
(define-public (clear-expired-knowledge (knowledge-id uint))
  (let
    (
      (user tx-sender)
      (current-time stacks-block-height)
      (cached-knowledge (map-get? user-knowledge-cache {user: user, knowledge-id: knowledge-id}))
      (user-stats (default-to
        {cache-size: u0, total-loads: u0, cache-hits: u0, cache-misses: u0, last-load-time: u0}
        (map-get? user-cache-stats user)
      ))
    )
    (asserts! (is-some cached-knowledge) err-knowledge-not-found)
    
    (map-set user-knowledge-cache {user: user, knowledge-id: knowledge-id} {
      knowledge-topic: (get knowledge-topic (unwrap-panic cached-knowledge)),
      prefetch-time: (get prefetch-time (unwrap-panic cached-knowledge)),
      expiry-time: (get expiry-time (unwrap-panic cached-knowledge)),
      priority: (get priority (unwrap-panic cached-knowledge)),
      is-active: false
    })
    
    (map-set user-cache-stats user {
      cache-size: (if (> (get cache-size user-stats) u0) (- (get cache-size user-stats) u1) u0),
      total-loads: (get total-loads user-stats),
      cache-hits: (get cache-hits user-stats),
      cache-misses: (get cache-misses user-stats),
      last-load-time: (get last-load-time user-stats)
    })
    
    (ok true)
  )
)

;; Schedule knowledge prefetch
(define-public (schedule-prefetch (knowledge-id uint) (slot uint) (scheduled-time uint))
  (let
    (
      (user tx-sender)
      (knowledge-data (map-get? knowledge-registry knowledge-id))
    )
    (asserts! (is-some (map-get? registered-user user)) err-user-not-registered)
    (asserts! (is-some knowledge-data) err-invalid-knowledge)
    (asserts! (< slot u10) err-invalid-priority)
    
    (map-set user-schedule {user: user, slot: slot} {
      scheduled-knowledge-id: knowledge-id,
      scheduled-time: scheduled-time,
      is-loaded: false
    })
    
    (ok true)
  )
)

;; Add knowledge to registry (owner only)
(define-public (add-knowledge (knowledge-id uint) (topic (string-ascii 100)) (complexity uint) (load-time uint) (effectiveness uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set knowledge-registry knowledge-id {
      topic: topic,
      complexity: complexity,
      load-time-required: load-time,
      usage-count: u0,
      effectiveness: effectiveness
    })
    
    (ok true)
  )
)

;; title: jit-competence-loader
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

