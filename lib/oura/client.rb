# frozen_string_literal: true

require 'net/http'
require 'json'
require 'uri'
require 'securerandom'
require_relative 'errors'

module Oura
  DEFAULT_BASE_URL = 'https://api.oura.com'
  VERSION = '0.1.0'

  class Client
    attr_reader :payments

    def initialize(api_key, base_url: nil, timeout: 30, max_retries: 2)
      raise Oura::Error.new('VALIDATION_ERROR', 'An Oura API key is required', 0) if api_key.nil? || api_key.empty?

      @api_key = api_key
      base = (base_url || DEFAULT_BASE_URL).chomp('/')
      unless base.start_with?('https://', 'http://localhost', 'http://127.0.0.1')
        raise Oura::Error.new('VALIDATION_ERROR', 'base_url must use https (localhost may use http)', 0)
      end

      @base_url = base
      @timeout = timeout
      @max_retries = max_retries
      @payments = Payments.new(self)
    end

    def balance
      request('GET', '/v1/merchants/me/balance')
    end

    def request(method, path, query: nil, body: nil, idempotency_key: nil)
      uri = URI(@base_url + path)
      uri.query = URI.encode_www_form(query) if query && !query.empty?

      req = build_request(method, uri, body, idempotency_key)

      last_err = nil
      (0..@max_retries).each do |attempt|
        begin
          response = perform(uri, req)
          status = response.code.to_i
          parsed = response.body.to_s.empty? ? {} : JSON.parse(response.body)

          return parsed if status.between?(200, 299)

          err = to_error(status, parsed)
          if (status == 429 || status >= 500) && attempt < @max_retries
            last_err = err
            sleep(backoff(attempt))
            next
          end
          raise err
        rescue Oura::Error
          raise
        rescue StandardError => e
          last_err = Oura::Error.new('CONNECTION_ERROR', e.message, 0)
          raise last_err unless attempt < @max_retries

          sleep(backoff(attempt))
        end
      end
      raise(last_err || Oura::Error.new('CONNECTION_ERROR', 'Request failed', 0))
    end

    private

    def build_request(method, uri, body, idempotency_key)
      klass = method == 'POST' ? Net::HTTP::Post : Net::HTTP::Get
      req = klass.new(uri)
      req['Authorization'] = "Bearer #{@api_key}"
      req['Accept'] = 'application/json'
      req['User-Agent'] = "oura-ruby/#{VERSION}"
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

    def to_error(status, parsed)
      err = parsed.is_a?(Hash) ? (parsed['error'] || {}) : {}
      Oura::Error.new(err['code'] || 'INTERNAL', err['message'] || "HTTP #{status}", status, err['details'])
    end

    def backoff(attempt)
      [1.0 * (2**attempt), 4.0].min
    end
  end

  class Payments
    def initialize(client)
      @client = client
    end

    # Create a payment. Auto-generates a UUID Idempotency-Key if omitted.
    def create(params, idempotency_key: nil)
      @client.request('POST', '/v1/payments', body: params, idempotency_key: idempotency_key || SecureRandom.uuid)
    end

    def retrieve(id)
      @client.request('GET', "/v1/payments/#{URI.encode_www_form_component(id)}")
    end

    def list(limit: nil, starting_after: nil)
      query = {}
      query[:limit] = limit unless limit.nil?
      query[:starting_after] = starting_after unless starting_after.nil?
      @client.request('GET', '/v1/payments', query: query)
    end

    def cancel(id)
      @client.request('POST', "/v1/payments/#{URI.encode_www_form_component(id)}/cancel")
    end
  end
end
