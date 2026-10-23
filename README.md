# oura (Ruby)

Official Oura payment gateway SDK for Ruby (2.6+). Zero runtime dependencies
(stdlib only). Server-side — holds your secret key.

```bash
gem install oura
```

## Accept a payment

```ruby
require 'oura'

oura = Oura::Client.new('sk_live_...') # or base_url: 'http://localhost:8080' in dev

payment = oura.payments.create(
  amount: 1000,                        # paisa -> NPR 10.00
  methods: %w[esewa khalti ime],
  return_url: 'https://shop.example.com/return'
)

redirect_to payment['checkout_url']    # Oura's hosted checkout
```

An `Idempotency-Key` is generated automatically; pass your own:

```ruby
oura.payments.create(params, idempotency_key: "order_#{order_id}")
```

Other calls:

```ruby
oura.payments.retrieve('pay_123')
oura.payments.list(limit: 20, starting_after: 'pay_123')
oura.payments.cancel('pay_123')
oura.balance
```

## Verify webhooks (Rails)

```ruby
def oura_webhook
  event = Oura::Webhooks.construct_event(
    request.raw_post,                       # RAW body
    request.headers['X-Oura-Signature'],
    ENV.fetch('OURA_WEBHOOK_SECRET')
  )
  fulfil(event['data']['payment_id']) if event['type'] == 'payment.succeeded'
  head :ok
rescue Oura::Error
  head :bad_request
end
```

`Oura::Webhooks.verify(raw, header, secret, 300)` returns a bool. Both use a
constant-time comparison and reject stale timestamps.

## Errors

```ruby
begin
  oura.payments.create(amount: -1, methods: ['esewa'])
rescue Oura::Error => e
  puts "#{e.code} #{e.status} #{e.message}"
end
```

## Test

```bash
ruby spec/webhooks_spec.rb
```
