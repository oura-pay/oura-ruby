# frozen_string_literal: true

# Dependency-free test runner: `ruby spec/webhooks_spec.rb`
$LOAD_PATH.unshift(File.expand_path('../lib', __dir__))

require 'openssl'
require 'oura'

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

check('accepts valid fresh', Oura::Webhooks.verify('{"id":"evt_1"}', sign('{"id":"evt_1"}', now), SECRET))
check('rejects tampered', !Oura::Webhooks.verify('{"id":"evt_1"} ', sign('{"id":"evt_1"}', now), SECRET))
check('rejects wrong secret', !Oura::Webhooks.verify('{}', sign('{}', now), 'wrong'))
check('rejects expired', !Oura::Webhooks.verify('{}', sign('{}', now - 600), SECRET))
check('rejects malformed', !Oura::Webhooks.verify('{}', 'garbage', SECRET))
check('rejects empty header', !Oura::Webhooks.verify('{}', '', SECRET))

event = Oura::Webhooks.construct_event('{"id":"evt_9","type":"payment.failed"}',
                                       sign('{"id":"evt_9","type":"payment.failed"}', now), SECRET)
check('construct_event parses', event['id'] == 'evt_9')

threw = false
begin
  Oura::Webhooks.construct_event('{}', 't=1,v1=deadbeef', SECRET)
rescue Oura::Error
  threw = true
end
check('construct_event raises on bad sig', threw)

if @failures.positive?
  puts "\n#{@failures} test(s) failed"
  exit 1
end
puts "\nAll tests passed"
