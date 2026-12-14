# frozen_string_literal: true

# Dependency-free test runner: `ruby spec/webhooks_spec.rb`
$LOAD_PATH.unshift(File.expand_path('../lib', __dir__))

require 'openssl'
require 'socket'
require 'ourapayment'

SECRET = 'whsec_test_secret_key_123456789'

def sign(payload, ts, secret = SECRET)
  v1 = OpenSSL::HMAC.hexdigest('SHA256', secret, "#{ts}.#{payload}")
  "t=#{ts},v1=#{v1}"
end

@failures = 0
def check(name, cond)
  if cond
    puts "  ok   #{name}"
  else
    puts "  FAIL #{name}"
    @failures += 1
  end
end

now = Time.now.to_i

check('accepts valid fresh', OuraPayment::Webhooks.verify('{"id":"evt_1"}', sign('{"id":"evt_1"}', now), SECRET))
check('rejects tampered', !OuraPayment::Webhooks.verify('{"id":"evt_1"} ', sign('{"id":"evt_1"}', now), SECRET))
check('rejects wrong secret', !OuraPayment::Webhooks.verify('{}', sign('{}', now), 'wrong'))
check('rejects expired', !OuraPayment::Webhooks.verify('{}', sign('{}', now - 600), SECRET))
check('rejects malformed', !OuraPayment::Webhooks.verify('{}', 'garbage', SECRET))
check('rejects empty header', !OuraPayment::Webhooks.verify('{}', '', SECRET))

event = OuraPayment::Webhooks.construct_event('{"id":"evt_9","type":"payment.failed"}',
                                       sign('{"id":"evt_9","type":"payment.failed"}', now), SECRET)
check('construct_event parses', event['id'] == 'evt_9')

threw = false
begin
  OuraPayment::Webhooks.construct_event('{}', 't=1,v1=deadbeef', SECRET)
rescue OuraPayment::Error
  threw = true
end
check('construct_event raises on bad sig', threw)

# --- Secret rotation: any matching v1 is valid.
good = sign('{"id":"evt_2"}', now).split('v1=')[1]
other = sign('{"id":"evt_2"}', now, 'whsec_other').split('v1=')[1]
check('rotation: other then good', OuraPayment::Webhooks.verify('{"id":"evt_2"}', "t=#{now},v1=#{other},v1=#{good}", SECRET))
check('rotation: good then other', OuraPayment::Webhooks.verify('{"id":"evt_2"}', "t=#{now},v1=#{good},v1=#{other}", SECRET))
check('rotation: no match rejected', !OuraPayment::Webhooks.verify('{"id":"evt_2"}', "t=#{now},v1=#{other}", SECRET))

# --- Return URL signature.
def signed_return(over = {})
  p = { 'payment_id' => 'pay_1', 'status' => 'succeeded', 'amount' => '12550', 'currency' => 'NPR',
        'method' => 'esewa', 'reference' => 'order_42', 'timestamp' => Time.now.to_i.to_s }.merge(over)
  canonical = %w[payment_id status amount currency method reference timestamp].map { |k| p[k].to_s }.join('|')
  p.merge('signature' => OpenSSL::HMAC.hexdigest('SHA256', SECRET, canonical))
end
R = OuraPayment::Returns
check('return: fresh and untouched', R.verify(signed_return, SECRET))
check('return: symbol keys work', R.verify(signed_return.transform_keys(&:to_sym), SECRET))
no_ref = signed_return('method' => '', 'reference' => '').reject { |k, _| %w[method reference].include?(k) }
check('return: missing method/reference sign as empty', R.verify(no_ref, SECRET))
check('return: changed status rejected', !R.verify(signed_return.merge('status' => 'failed'), SECRET))
check('return: changed amount rejected', !R.verify(signed_return.merge('amount' => '100'), SECRET))
check('return: wrong secret rejected', !R.verify(signed_return, 'whsec_wrong'))
check('return: old timestamp rejected', !R.verify(signed_return('timestamp' => (Time.now.to_i - 3600).to_s), SECRET))
check('return: array parameter rejected', !R.verify(signed_return.merge('status' => ['succeeded']), SECRET))

# --- Client against a tiny local fake API.
SEEN = []
REPLIES = []
server = TCPServer.new('127.0.0.1', 0)
port = server.addr[1]
Thread.new do
  loop do
    sock = server.accept
    request_line = sock.gets.to_s
    headers = {}
    while (line = sock.gets) && line != "\r\n"
      k, v = line.split(':', 2)
      headers[k.downcase] = v.strip
    end
    body = headers['content-length'] ? sock.read(headers['content-length'].to_i) : ''
    method, path = request_line.split(' ')
    SEEN << { method: method, path: path, headers: headers, body: body }
    status, payload, extra = REPLIES.shift || [200, {}, {}]
    json = JSON.generate(payload)
    head = ["HTTP/1.1 #{status} X", 'Content-Type: application/json', "Content-Length: #{json.bytesize}", 'Connection: close']
    (extra || {}).each { |k, v| head << "#{k}: #{v}" }
    sock.write(head.join("\r\n") + "\r\n\r\n" + json)
    sock.close
  end
end
OuraPayment::Client.backoff_scale = 0
oura = OuraPayment::Client.new('sk_test_abc', base_url: "http://127.0.0.1:#{port}")
def reset(*replies)
  SEEN.clear
  REPLIES.replace(replies)
end

reset([201, { 'id' => 'pay_1' }])
pay = oura.payments.create({ amount: 5000, methods: ['esewa'] }, idempotency_key: 'order-1')
r = SEEN[0]
check('create: returns the payment', pay['id'] == 'pay_1')
check('create: POST with key and Idempotency-Key', r[:method] == 'POST' && r[:path] == '/v1/payments' &&
  r[:headers]['authorization'] == 'Bearer sk_test_abc' && r[:headers]['idempotency-key'] == 'order-1')
check('create: user agent', r[:headers]['user-agent'].start_with?('ourapayment-ruby/'))
check('create: JSON body', JSON.parse(r[:body]) == { 'amount' => 5000, 'methods' => ['esewa'] })

reset([400, { 'error' => { 'code' => 'VALIDATION_ERROR', 'message' => 'bad' } }, { 'x-request-id' => 'req_9' }])
begin
  oura.payments.retrieve('pay_x')
  check('error: raised', false)
rescue OuraPayment::Error => e
  check('error: code, status and request id', e.code == 'VALIDATION_ERROR' && e.status == 400 && e.request_id == 'req_9')
end

reset([503, {}], [200, { 'data' => [], 'has_more' => false }])
page = oura.payments.list(limit: 5)
check('list: GET retried after 503', page == { 'data' => [], 'has_more' => false } && SEEN.size == 2 && SEEN[1][:path] == '/v1/payments?limit=5')

reset([503, {}])
begin
  oura.payments.cancel('pay_1')
rescue OuraPayment::Error
  nil
end
check('cancel: not retried (no Idempotency-Key)', SEEN.size == 1)

reset([201, { 'id' => 'rf_1' }], [200, { 'data' => [] }])
refund = oura.refunds.create('pay_1', amount: 1000, reason: 'damaged')
r = SEEN[0]
check('refund: create', refund['id'] == 'rf_1' && r[:path] == '/v1/payments/pay_1/refunds' &&
  r[:headers]['idempotency-key'].size >= 8 && JSON.parse(r[:body]) == { 'amount' => 1000, 'reason' => 'damaged' })
check('refund: list', oura.refunds.list('pay_1') == { 'data' => [] })

threw = false
begin
  OuraPayment::Client.new('sk_test_abc', base_url: 'http://api.example.com')
rescue OuraPayment::Error
  threw = true
end
check('plain http refused (except localhost)', threw)

if @failures.positive?
  puts "\n#{@failures} test(s) failed"
  exit 1
end
puts "\nAll tests passed"
