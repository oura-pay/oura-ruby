# frozen_string_literal: true

require 'net/http'
require 'json'
require 'uri'
require 'securerandom'
require_relative 'errors'

module OuraPayment
  DEFAULT_BASE_URL = 'https://api.ourapayment.com'
  VERSION = '0.1.0'

  class Client
    attr_reader :payments, :refunds

    def initialize(api_key, base_url: nil, timeout: 30, max_retries: 2)
      raise OuraPayment::Error.new('VALIDATION_ERROR', 'An API key (sk_test_... or sk_live_...) is required', 0) if api_key.nil? || api_key.empty?

      @api_key = api_key
      base = (base_url || DEFAULT_BASE_URL).chomp('/')
      unless base.start_with?('https://', 'http://localhost', 'http://127.0.0.1')
        raise OuraPayment::Error.new('VALIDATION_ERROR', 'base_url must use https (localhost may use http)', 0)
      end

      @base_url = base
      @timeout = timeout
      @max_retries = max_retries
      @payments = Payments.new(self)
      @refunds = Refunds.new(self)
    end

    def request(method, path, query: nil, body: nil, idempotency_key: nil)
      uri = URI(@base_url + path)
      uri.query = URI.encode_www_form(query) if query && !query.empty?

      req = build_request(method, uri, body, idempotency_key)

      # Retrying is safe only when the server can tell a retry from a new request.
      retryable = method == 'GET' || !idempotency_key.nil?
      last_err = nil
      (0..@max_retries).each do |attempt|
        begin
          response = perform(uri, req)
          status = response.code.to_i
          parsed = begin
            response.body.to_s.empty? ? {} : JSON.parse(response.body)
          rescue JSON::ParserError
            {}
          end

          return parsed if status.between?(200, 299)

          err = to_error(status, parsed, response['x-request-id'])
          if retryable && (status == 429 || status >= 500) && attempt < @max_retries
            last_err = err
            sleep(backoff(attempt))
            next
          end
          raise err
        rescue OuraPayment::Error
          raise
        rescue StandardError => e
          last_err = OuraPayment::Error.new('CONNECTION_ERROR', e.message, 0)
          raise last_err unless retryable && attempt < @max_retries

          sleep(backoff(attempt))
        end
      end
      raise(last_err || OuraPayment::Error.new('CONNECTION_ERROR', 'Request failed', 0))
    end

    private

    def build_request(method, uri, body, idempotency_key)
      klass = method == 'POST' ? Net::HTTP::Post : Net::HTTP::Get
      req = klass.new(uri)
      req['Authorization'] = "Bearer #{@api_key}"
      req['Accept'] = 'application/json'
      req['User-Agent'] = "ourapayment-ruby/#{VERSION}"
      req['Idempotency-Key'] = idempotency_key if idempotency_key
      if body
        req['Content-Type'] = 'application/json'
        req.body = JSON.generate(body)
      end
      req
    end

    def perform(uri, req)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == 'https'
      http.verify_mode = OpenSSL::SSL::VERIFY_PEER # TLS verification always on
      http.open_timeout = @timeout
      http.read_timeout = @timeout
      http.request(req)
    end

    def to_error(status, parsed, request_id)
      err = parsed.is_a?(Hash) ? (parsed['error'] || {}) : {}
      OuraPayment::Error.new(err['code'] || 'INTERNAL', err['message'] || "HTTP #{status}", status, err['details'], request_id)
    end

    def backoff(attempt)
      [1.0 * (2**attempt), 4.0].min * Client.backoff_scale
    end

    class << self
      attr_writer :backoff_scale

      def backoff_scale
        @backoff_scale || 1 # tests set 0
      end
    end
  end

  class Payments
    def initialize(client)
      @client = client
    end

    # Create a payment, then send the customer to its checkout_url.
    # params: amount (paisa), methods (esewa, khalti, fonepay) and optional currency, reference,
    # description, metadata, return_url, expires_in. A random Idempotency-Key is generated if you
    # don't pass one (e.g. your order ID).
    def create(params, idempotency_key: nil)
      @client.request('POST', '/v1/payments', body: params, idempotency_key: idempotency_key || SecureRandom.uuid)
    end

    def retrieve(id)
      @client.request('GET', "/v1/payments/#{URI.encode_www_form_component(id)}")
    end

    # One page: { 'data' => [...], 'has_more' => bool }. Pass the last ID as starting_after.
    def list(limit: nil, starting_after: nil)
      query = {}
      query[:limit] = limit unless limit.nil?
      query[:starting_after] = starting_after unless starting_after.nil?
      @client.request('GET', '/v1/payments', query: query)
    end

    # Cancel a payment that is not paid yet (status created or pending).
    def cancel(id)
      @client.request('POST', "/v1/payments/#{URI.encode_www_form_component(id)}/cancel")
    end
  end

  class Refunds
    def initialize(client)
      @client = client
    end

    # Refund part or all of a succeeded payment (amount in paisa).
    def create(payment_id, amount:, reason: nil, idempotency_key: nil)
      body = { amount: amount }
      body[:reason] = reason unless reason.nil?
      @client.request('POST', "/v1/payments/#{URI.encode_www_form_component(payment_id)}/refunds",
                      body: body, idempotency_key: idempotency_key || SecureRandom.uuid)
    end

    def list(payment_id)
      @client.request('GET', "/v1/payments/#{URI.encode_www_form_component(payment_id)}/refunds")
    end
  end
end
