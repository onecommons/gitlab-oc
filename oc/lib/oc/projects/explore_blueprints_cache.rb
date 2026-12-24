# frozen_string_literal: true

module OC
  module Projects
    # OC Change -- each tab's first page as an anonymous visitor sees it,
    # embedded in /explore/blueprints so the tabs draw without a GraphQL
    # request. RefreshExploreBlueprintsCacheWorker rewrites it; the page only
    # reads it, so a miss leaves the page as it would be without the cache.
    module ExploreBlueprintsCache
      QUERY = File.read(Rails.root.join('oc/app/graphql/queries/explore_blueprints.query.graphql'))

      # What TabView requests for each tab with nothing in the URL.
      # Apollo keys its cache on them, so the null cursors must stay null
      # rather than absent. The jest spec reads this file to check them.
      VARIABLES = ::Gitlab::Json::SafeParser.parse(
        File.read(Rails.root.join('oc/app/graphql/queries/explore_blueprints_initial_variables.json'))
      ).freeze

      # Twice the refresh interval: one missed run doesn't empty it, and a
      # stopped Sidekiq can't leave it stale for long.
      EXPIRES_IN = 10.minutes

      CACHE_KEY = "oc:explore_blueprints:#{Digest::SHA256.hexdigest(QUERY + VARIABLES.to_json)}".freeze

      def self.read
        Rails.cache.read(CACHE_KEY)
      end

      # Runs with no user, so the pages hold only public blueprints and can
      # be shown to every anonymous visitor.
      def self.refresh
        results = VARIABLES.values.map do |variables|
          GitlabSchema.execute(QUERY, variables: variables, context: { current_user: nil }).to_h
        end
        return false if results.any? { |result| result['errors'].present? || result['data'].nil? }

        pages = VARIABLES.values.zip(results).map do |variables, result|
          { variables: variables, data: result['data'] }
        end

        Rails.cache.write(CACHE_KEY, ::Gitlab::Json.dump(pages), expires_in: EXPIRES_IN)
      end
    end
  end
end
