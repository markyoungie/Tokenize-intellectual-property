;; IP Tokenization Smart Contract
;; Tokenizes intellectual property rights with fractional ownership

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-insufficient-balance (err u104))
(define-constant err-invalid-amount (err u105))
(define-constant err-transfer-failed (err u106))
(define-constant err-not-for-sale (err u107))

;; Data Variables
(define-data-var ip-nonce uint u0)

;; Data Maps
(define-map ip-registry
  { ip-id: uint }
  {
    creator: principal,
    title: (string-ascii 100),
    description: (string-utf8 500),
    total-tokens: uint,
    royalty-percentage: uint,
    metadata-uri: (string-ascii 256),
    created-at: uint,
    is-active: bool
  }
)

(define-map token-balances
  { ip-id: uint, owner: principal }
  { balance: uint }
)

(define-map token-listings
  { ip-id: uint, seller: principal }
  {
    tokens-for-sale: uint,
    price-per-token: uint,
    is-listed: bool
  }
)

(define-map royalty-earnings
  { ip-id: uint, beneficiary: principal }
  { amount: uint }
)

(define-map ip-licenses
  { ip-id: uint, licensee: principal }
  {
    license-type: (string-ascii 50),
    is-active: bool,
    license-fee: uint
  }
)

;; Read-only functions

(define-read-only (get-ip-details (ip-id uint))
  (map-get? ip-registry { ip-id: ip-id })
)

(define-read-only (get-token-balance (ip-id uint) (owner principal))
  (default-to 
    { balance: u0 }
    (map-get? token-balances { ip-id: ip-id, owner: owner })
  )
)

(define-read-only (get-listing (ip-id uint) (seller principal))
  (map-get? token-listings { ip-id: ip-id, seller: seller })
)

(define-read-only (get-royalty-earnings (ip-id uint) (beneficiary principal))
  (default-to
    { amount: u0 }
    (map-get? royalty-earnings { ip-id: ip-id, beneficiary: beneficiary })
  )
)

(define-read-only (get-license (ip-id uint) (licensee principal))
  (map-get? ip-licenses { ip-id: ip-id, licensee: licensee })
)

(define-read-only (get-current-nonce)
  (var-get ip-nonce)
)

;; Private functions

(define-private (increment-nonce)
  (begin
    (var-set ip-nonce (+ (var-get ip-nonce) u1))
    (var-get ip-nonce)
  )
)

;; Public functions

(define-public (create-ip-token 
    (title (string-ascii 100))
    (description (string-utf8 500))
    (total-tokens uint)
    (royalty-percentage uint)
    (metadata-uri (string-ascii 256))
  )
  (let
    (
      (new-ip-id (increment-nonce))
      (timestamp (unwrap-panic (get-stacks-block-info? time u0)))
    )
    (asserts! (> total-tokens u0) err-invalid-amount)
    (asserts! (<= royalty-percentage u100) err-invalid-amount)
    
    ;; Register the IP
    (map-set ip-registry
      { ip-id: new-ip-id }
      {
        creator: tx-sender,
        title: title,
        description: description,
        total-tokens: total-tokens,
        royalty-percentage: royalty-percentage,
        metadata-uri: metadata-uri,
        created-at: timestamp,
        is-active: true
      }
    )
    
    ;; Assign all tokens to creator
    (map-set token-balances
      { ip-id: new-ip-id, owner: tx-sender }
      { balance: total-tokens }
    )
    
    (ok new-ip-id)
  )
)

(define-public (transfer-tokens (ip-id uint) (amount uint) (recipient principal))
  (let
    (
      (sender-balance (get balance (get-token-balance ip-id tx-sender)))
      (recipient-balance (get balance (get-token-balance ip-id recipient)))
    )
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; Update sender balance
    (map-set token-balances
      { ip-id: ip-id, owner: tx-sender }
      { balance: (- sender-balance amount) }
    )
    
    ;; Update recipient balance
    (map-set token-balances
      { ip-id: ip-id, owner: recipient }
      { balance: (+ recipient-balance amount) }
    )
    
    (ok true)
  )
)

(define-public (list-tokens-for-sale (ip-id uint) (amount uint) (price-per-token uint))
  (let
    (
      (balance (get balance (get-token-balance ip-id tx-sender)))
    )
    (asserts! (is-some (get-ip-details ip-id)) err-not-found)
    (asserts! (>= balance amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (> price-per-token u0) err-invalid-amount)
    
    (map-set token-listings
      { ip-id: ip-id, seller: tx-sender }
      {
        tokens-for-sale: amount,
        price-per-token: price-per-token,
        is-listed: true
      }
    )
    
    (ok true)
  )
)

(define-public (cancel-listing (ip-id uint))
  (let
    (
      (listing (unwrap! (get-listing ip-id tx-sender) err-not-found))
    )
    (map-set token-listings
      { ip-id: ip-id, seller: tx-sender }
      (merge listing { is-listed: false })
    )
    
    (ok true)
  )
)

(define-public (buy-tokens (ip-id uint) (seller principal) (amount uint))
  (let
    (
      (listing (unwrap! (get-listing ip-id seller) err-not-found))
      (seller-balance (get balance (get-token-balance ip-id seller)))
      (buyer-balance (get balance (get-token-balance ip-id tx-sender)))
      (total-cost (* (get price-per-token listing) amount))
      (ip-data (unwrap! (get-ip-details ip-id) err-not-found))
      (royalty-amount (/ (* total-cost (get royalty-percentage ip-data)) u100))
      (seller-amount (- total-cost royalty-amount))
    )
    (asserts! (get is-listed listing) err-not-for-sale)
    (asserts! (>= (get tokens-for-sale listing) amount) err-insufficient-balance)
    (asserts! (> amount u0) err-invalid-amount)
    
    ;; Transfer payment to seller
    (try! (stx-transfer? seller-amount tx-sender seller))
    
    ;; Transfer royalty to creator
    (try! (stx-transfer? royalty-amount tx-sender (get creator ip-data)))
    
    ;; Update royalty earnings
    (map-set royalty-earnings
      { ip-id: ip-id, beneficiary: (get creator ip-data) }
      { amount: (+ (get amount (get-royalty-earnings ip-id (get creator ip-data))) royalty-amount) }
    )
    
    ;; Transfer tokens
    (map-set token-balances
      { ip-id: ip-id, owner: seller }
      { balance: (- seller-balance amount) }
    )
    
    (map-set token-balances
      { ip-id: ip-id, owner: tx-sender }
      { balance: (+ buyer-balance amount) }
    )
    
    ;; Update listing
    (map-set token-listings
      { ip-id: ip-id, seller: seller }
      {
        tokens-for-sale: (- (get tokens-for-sale listing) amount),
        price-per-token: (get price-per-token listing),
        is-listed: (> (- (get tokens-for-sale listing) amount) u0)
      }
    )
    
    (ok true)
  )
)

(define-public (grant-license 
    (ip-id uint) 
    (licensee principal) 
    (license-type (string-ascii 50))
    (license-fee uint)
  )
  (let
    (
      (ip-data (unwrap! (get-ip-details ip-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator ip-data)) err-unauthorized)
    
    ;; Transfer license fee
    (try! (stx-transfer? license-fee licensee tx-sender))
    
    ;; Grant license
    (map-set ip-licenses
      { ip-id: ip-id, licensee: licensee }
      {
        license-type: license-type,
        is-active: true,
        license-fee: license-fee
      }
    )
    
    (ok true)
  )
)

(define-public (revoke-license (ip-id uint) (licensee principal))
  (let
    (
      (ip-data (unwrap! (get-ip-details ip-id) err-not-found))
      (license (unwrap! (get-license ip-id licensee) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator ip-data)) err-unauthorized)
    
    (map-set ip-licenses
      { ip-id: ip-id, licensee: licensee }
      (merge license { is-active: false })
    )
    
    (ok true)
  )
)

(define-public (deactivate-ip (ip-id uint))
  (let
    (
      (ip-data (unwrap! (get-ip-details ip-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get creator ip-data)) err-unauthorized)
    
    (map-set ip-registry
      { ip-id: ip-id }
      (merge ip-data { is-active: false })
    )
    
    (ok true)
  )
)