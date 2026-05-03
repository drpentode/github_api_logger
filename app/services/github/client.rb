module Github
  class Client
    BASE_URL   = "https://api.github.com"
    USER_AGENT = "strongmind-ingest/1.0 (+contact: ops@example.com)"

    Response = Data.define(:status, :headers, :body, :etag, :rate_remaining, :rate_reset_at)

    def initialize(connection: build_connection)
      @connection = connection
    end

    def get(path, headers: {})
      response = @connection.get(path) do |req|
        headers.each { |k, v| req.headers[k] = v }
      end
      Response.new(
        status:           response.status,
        headers:          response.headers,
        body:             response.body,
        etag:             response.headers["etag"],
        rate_remaining:   response.headers["x-ratelimit-remaining"]&.to_i,
        rate_reset_at:    response.headers["x-ratelimit-reset"]&.to_i&.then { |t| Time.at(t) }
      )
    end

    def events(etag: nil)
      headers = etag ? { "If-None-Match" => etag } : {}
      get("/events", headers: headers)
    end

    def fetch(absolute_url)
      get(absolute_url.delete_prefix(BASE_URL))
    end

    private

    def build_connection
      Faraday.new(url: BASE_URL, headers: { "User-Agent" => USER_AGENT, "Accept" => "application/vnd.github+json" }) do |f|
        f.use Github::Middleware::ConditionalGet
        f.use Github::Middleware::RateLimitState
        f.use Github::Middleware::TokenBucket
        f.request :retry, max: 2, interval: 0.5, backoff_factor: 2,
                  retry_statuses: [502, 503, 504], methods: %i[get]
        f.response :json, content_type: /\bjson$/
        f.adapter :net_http
      end
    end
  end
end
