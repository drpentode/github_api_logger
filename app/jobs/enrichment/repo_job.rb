module Enrichment
  class RepoJob < ApplicationJob
    queue_as :enrich

    def perform(github_id)
      # implemented in section 3
    end
  end
end
