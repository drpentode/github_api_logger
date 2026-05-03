module Github
  module Middleware
    class ConditionalGet < Faraday::Middleware
      def call(env)
        @app.call(env)
      end
    end
  end
end
