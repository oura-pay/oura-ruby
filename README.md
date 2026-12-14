# ourapayment (Ruby)

Ruby SDK for [OuraPayment](https://ourapayment.com): take eSewa, Khalti and Fonepay payments in Nepal with
one integration. Server-side only: it holds your secret key. No dependencies.

```bash
gem install ourapayment
# or in a Gemfile: gem 'ourapayment'
```

Needs Ruby 2.6 or later.

## Take a payment

```ruby
require 'ourapayment'

oura = OuraPayment::Client.new(ENV.fetch('OURA_SECRET_KEY')) # sk_test_... or sk_live_...

payment = oura.payments.create(
  {
    amount: 125_050, # paisa: NPR 1,250.50
    methods: %w[esewa khalti fonepay],
    reference: 'order_1234',
    return_url: 'https://shop.example.com/oura/return'
  },
  idempotency_key: 'order_1234' # optional: makes a retry return the same payment
)

redirect_to payment['checkout_url'], allow_other_host: true
```

Checkout shows only the methods your account can take right now. Through `khalti` the customer can also
pay with connectIPS, mobile banking or a card.

Other calls:

```ruby
oura.payments.retrieve('pay_...')
oura.payments.list(limit: 20, starting_after: 'pay_...') # { 'data' => [...], 'has_more' => bool }
oura.payments.cancel('pay_...')                          # only while not paid

oura.refunds.create('pay_...', amount: 5000, reason: 'damaged item')
oura.refunds.list('pay_...')                             # { 'data' => [...] }
```

## Confirm the payment with the webhook

The webhook is the reliable confirmation: it arrives even if the customer closes the browser. Verify it
against the **raw** request body.

```ruby
# Rails controller (skip CSRF for this action)
def oura_webhook
  event = OuraPayment::Webhooks.construct_event(request.raw_post, request.headers['X-Oura-Signature'].to_s, ENV.fetch('OURA_WEBHOOK_SECRET'))
  if event['type'] == 'payment.succeeded'
    # Mark the order event['data']['reference'] as paid, once. Check event['data']['amount'].
  end
  head :ok
rescue OuraPayment::Error
  head :bad_request
end
```

Event types: `payment.succeeded`, `payment.failed`, `payment.expired`, `payment.cancelled`, and for refunds
`refund.succeeded`, `refund.failed` and `refund.manual_required` (eSewa and Fonepay: finish it in their portal).

## Check the return URL

When the customer comes back, OuraPayment adds signed parameters to your `return_url`. Check them before you
show "paid", and find the order by `payment_id` or `reference`, never by a parameter you added yourself.

```ruby
def oura_return
  return head(:bad_request) unless OuraPayment::Returns.verify(request.query_parameters, ENV.fetch('OURA_WEBHOOK_SECRET'))
  # params[:status] is now trustworthy for display. The webhook still marks the order paid.
end
```

## Errors

Every failed call raises `OuraPayment::Error` with `code` (for example `VALIDATION_ERROR`, `UNAUTHORIZED`,
`CONFLICT`, `RATE_LIMITED`), `status`, `message` and `request_id`. Reads and calls with an Idempotency-Key
are retried twice on network errors, 429 and 5xx.

```ruby
OuraPayment::Client.new(key, base_url: 'https://api.ourapayment.com', timeout: 30, max_retries: 2)
```

## Development

```bash
ruby spec/sdk_spec.rb
```

## Links

* Docs: <https://docs.ourapayment.com/sdks/ruby/>
* API reference: <https://docs.ourapayment.com/api/>
* Report a security issue: security@ourapayment.com

MIT licensed. Contributions are welcome.
