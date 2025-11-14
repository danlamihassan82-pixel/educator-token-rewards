;; Educator Token Rewards System
;; A platform for rewarding teachers who create and share open educational content

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-registered (err u101))
(define-constant err-already-registered (err u102))
(define-constant err-not-found (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-already-validated (err u105))
(define-constant err-not-validated (err u106))
(define-constant err-invalid-rating (err u107))
(define-constant err-self-action (err u108))
(define-constant err-insufficient-validators (err u109))
(define-constant err-already-claimed (err u110))
(define-constant err-no-rewards (err u111))
(define-constant err-invalid-params (err u112))

;; Data Variables
(define-data-var next-content-id uint u1)
(define-data-var base-reward uint u1000)
(define-data-var tokens-per-view uint u10)
(define-data-var bonus-multiplier uint u150)
(define-data-var min-validators-required uint u3)
(define-data-var total-educators uint u0)
(define-data-var total-content-submitted uint u0)
(define-data-var total-rewards-distributed uint u0)

;; Fungible Token Definition
(define-fungible-token educator-token)

;; Data Maps
(define-map educators
  principal
  {
    registered-at: uint,
    content-count: uint,
    total-earned: uint,
    reputation-score: uint,
    is-validator: bool
  }
)

(define-map content-registry
  uint
  {
    creator: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    content-hash: (string-ascii 64),
    subject-area: (string-ascii 50),
    submitted-at: uint,
    is-validated: bool,
    validation-count: uint,
    view-count: uint,
    total-ratings: uint,
    rating-sum: uint,
    endorsement-count: uint,
    rewards-claimed: bool,
    total-rewards-paid: uint
  }
)

(define-map content-validations
  { content-id: uint, validator: principal }
  {
    approved: bool,
    quality-score: uint,
    validated-at: uint
  }
)

(define-map content-ratings
  { content-id: uint, rater: principal }
  {
    rating: uint,
    rated-at: uint
  }
)

(define-map content-endorsements
  { content-id: uint, endorser: principal }
  {
    endorsed-at: uint
  }
)

;; Private Functions
(define-private (is-educator (account principal))
  (is-some (map-get? educators account))
)

(define-private (calculate-average-rating (total-ratings uint) (rating-sum uint))
  (if (> total-ratings u0)
    (/ rating-sum total-ratings)
    u0
  )
)

(define-private (calculate-content-rewards (content-id uint))
  (let
    (
      (content (unwrap! (map-get? content-registry content-id) u0))
      (base (var-get base-reward))
      (view-rewards (* (get view-count content) (var-get tokens-per-view)))
      (avg-rating (calculate-average-rating (get total-ratings content) (get rating-sum content)))
      (rating-bonus (if (>= avg-rating u4) (* base (/ (var-get bonus-multiplier) u100)) u0))
      (endorsement-bonus (* (get endorsement-count content) u50))
    )
    (+ base (+ view-rewards (+ rating-bonus endorsement-bonus)))
  )
)

;; Public Functions
(define-public (register-educator)
  (let
    (
      (caller tx-sender)
    )
    (asserts! (not (is-educator caller)) err-already-registered)
    (map-set educators caller
      {
        registered-at: stacks-block-height,
        content-count: u0,
        total-earned: u0,
        reputation-score: u100,
        is-validator: false
      }
    )
    (var-set total-educators (+ (var-get total-educators) u1))
    (ok true)
  )
)

(define-public (submit-content (title (string-ascii 100)) (description (string-ascii 500)) (content-hash (string-ascii 64)) (subject-area (string-ascii 50)))
  (let
    (
      (caller tx-sender)
      (content-id (var-get next-content-id))
      (educator-data (unwrap! (map-get? educators caller) err-not-registered))
    )
    (asserts! (> (len title) u0) err-invalid-params)
    (asserts! (> (len content-hash) u0) err-invalid-params)
    (map-set content-registry content-id
      {
        creator: caller,
        title: title,
        description: description,
        content-hash: content-hash,
        subject-area: subject-area,
        submitted-at: stacks-block-height,
        is-validated: false,
        validation-count: u0,
        view-count: u0,
        total-ratings: u0,
        rating-sum: u0,
        endorsement-count: u0,
        rewards-claimed: false,
        total-rewards-paid: u0
      }
    )
    (map-set educators caller
      (merge educator-data { content-count: (+ (get content-count educator-data) u1) })
    )
    (var-set next-content-id (+ content-id u1))
    (var-set total-content-submitted (+ (var-get total-content-submitted) u1))
    (ok content-id)
  )
)

(define-public (add-validator (validator-address principal))
  (let
    (
      (educator-data (unwrap! (map-get? educators validator-address) err-not-registered))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set educators validator-address
      (merge educator-data { is-validator: true })
    )
    (ok true)
  )
)

(define-public (validate-content (content-id uint) (approved bool) (quality-score uint))
  (let
    (
      (caller tx-sender)
      (content (unwrap! (map-get? content-registry content-id) err-not-found))
      (validator-data (unwrap! (map-get? educators caller) err-not-registered))
      (validation-key { content-id: content-id, validator: caller })
    )
    (asserts! (get is-validator validator-data) err-unauthorized)
    (asserts! (not (is-eq caller (get creator content))) err-self-action)
    (asserts! (is-none (map-get? content-validations validation-key)) err-already-validated)
    (asserts! (<= quality-score u100) err-invalid-params)
    (map-set content-validations validation-key
      {
        approved: approved,
        quality-score: quality-score,
        validated-at: stacks-block-height
      }
    )
    (let
      (
        (new-validation-count (+ (get validation-count content) u1))
        (is-now-validated (>= new-validation-count (var-get min-validators-required)))
      )
      (map-set content-registry content-id
        (merge content {
          validation-count: new-validation-count,
          is-validated: is-now-validated
        })
      )
      (ok is-now-validated)
    )
  )
)

(define-public (record-view (content-id uint))
  (let
    (
      (content (unwrap! (map-get? content-registry content-id) err-not-found))
    )
    (asserts! (get is-validated content) err-not-validated)
    (map-set content-registry content-id
      (merge content { view-count: (+ (get view-count content) u1) })
    )
    (ok true)
  )
)

(define-public (rate-content (content-id uint) (rating uint))
  (let
    (
      (caller tx-sender)
      (content (unwrap! (map-get? content-registry content-id) err-not-found))
      (rating-key { content-id: content-id, rater: caller })
      (existing-rating (map-get? content-ratings rating-key))
    )
    (asserts! (get is-validated content) err-not-validated)
    (asserts! (and (>= rating u1) (<= rating u5)) err-invalid-rating)
    (asserts! (not (is-eq caller (get creator content))) err-self-action)
    (if (is-some existing-rating)
      (let
        (
          (old-rating (get rating (unwrap-panic existing-rating)))
          (new-rating-sum (+ (- (get rating-sum content) old-rating) rating))
        )
        (map-set content-ratings rating-key { rating: rating, rated-at: stacks-block-height })
        (map-set content-registry content-id
          (merge content { rating-sum: new-rating-sum })
        )
        (ok true)
      )
      (begin
        (map-set content-ratings rating-key { rating: rating, rated-at: stacks-block-height })
        (map-set content-registry content-id
          (merge content {
            total-ratings: (+ (get total-ratings content) u1),
            rating-sum: (+ (get rating-sum content) rating)
          })
        )
        (ok true)
      )
    )
  )
)

(define-public (endorse-content (content-id uint))
  (let
    (
      (caller tx-sender)
      (content (unwrap! (map-get? content-registry content-id) err-not-found))
      (endorser-data (unwrap! (map-get? educators caller) err-not-registered))
      (endorsement-key { content-id: content-id, endorser: caller })
    )
    (asserts! (get is-validated content) err-not-validated)
    (asserts! (not (is-eq caller (get creator content))) err-self-action)
    (asserts! (is-none (map-get? content-endorsements endorsement-key)) err-already-validated)
    (map-set content-endorsements endorsement-key { endorsed-at: stacks-block-height })
    (map-set content-registry content-id
      (merge content { endorsement-count: (+ (get endorsement-count content) u1) })
    )
    (ok true)
  )
)

(define-public (claim-rewards (content-id uint))
  (let
    (
      (caller tx-sender)
      (content (unwrap! (map-get? content-registry content-id) err-not-found))
      (educator-data (unwrap! (map-get? educators caller) err-not-registered))
      (rewards (calculate-content-rewards content-id))
    )
    (asserts! (is-eq caller (get creator content)) err-unauthorized)
    (asserts! (get is-validated content) err-not-validated)
    (asserts! (not (get rewards-claimed content)) err-already-claimed)
    (asserts! (> rewards u0) err-no-rewards)
    (try! (ft-mint? educator-token rewards caller))
    (map-set content-registry content-id
      (merge content {
        rewards-claimed: true,
        total-rewards-paid: rewards
      })
    )
    (map-set educators caller
      (merge educator-data {
        total-earned: (+ (get total-earned educator-data) rewards),
        reputation-score: (+ (get reputation-score educator-data) u10)
      })
    )
    (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) rewards))
    (ok rewards)
  )
)

(define-public (update-base-reward (new-reward uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set base-reward new-reward)
    (ok true)
  )
)

(define-public (update-tokens-per-view (new-amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set tokens-per-view new-amount)
    (ok true)
  )
)

(define-public (update-min-validators (new-minimum uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-minimum u0) err-invalid-params)
    (var-set min-validators-required new-minimum)
    (ok true)
  )
)

;; Read-Only Functions
(define-read-only (get-educator-info (educator principal))
  (map-get? educators educator)
)

(define-read-only (get-content-details (content-id uint))
  (map-get? content-registry content-id)
)

(define-read-only (get-validation-info (content-id uint) (validator principal))
  (map-get? content-validations { content-id: content-id, validator: validator })
)

(define-read-only (get-content-rating (content-id uint) (rater principal))
  (map-get? content-ratings { content-id: content-id, rater: rater })
)

(define-read-only (get-endorsement-status (content-id uint) (endorser principal))
  (is-some (map-get? content-endorsements { content-id: content-id, endorser: endorser }))
)

(define-read-only (calculate-pending-rewards (content-id uint))
  (let
    (
      (content (unwrap! (map-get? content-registry content-id) u0))
    )
    (if (get rewards-claimed content)
      u0
      (calculate-content-rewards content-id)
    )
  )
)

(define-read-only (get-average-content-rating (content-id uint))
  (let
    (
      (content (unwrap! (map-get? content-registry content-id) u0))
    )
    (calculate-average-rating (get total-ratings content) (get rating-sum content))
  )
)

(define-read-only (get-platform-stats)
  {
    total-educators: (var-get total-educators),
    total-content: (var-get total-content-submitted),
    total-rewards: (var-get total-rewards-distributed),
    base-reward: (var-get base-reward),
    tokens-per-view: (var-get tokens-per-view),
    min-validators: (var-get min-validators-required)
  }
)

(define-read-only (get-token-balance (account principal))
  (ok (ft-get-balance educator-token account))
)

(define-read-only (get-next-content-id)
  (var-get next-content-id)
)

(define-read-only (is-registered-educator (account principal))
  (is-educator account)
)

(define-read-only (is-validator (account principal))
  (match (map-get? educators account)
    educator-data (get is-validator educator-data)
    false
  )
)

(define-read-only (get-content-creator (content-id uint))
  (match (map-get? content-registry content-id)
    content (some (get creator content))
    none
  )
)

;; title: educator-rewards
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

