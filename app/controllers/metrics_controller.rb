class MetricsController < ApplicationController
  def show
    response.headers["Content-Type"] = Prometheus::Client::Formats::Text::CONTENT_TYPE
    render plain: Prometheus::Client::Formats::Text.marshal(Prometheus::Client.registry)
  end
end
