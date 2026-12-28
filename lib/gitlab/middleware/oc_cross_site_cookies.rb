# frozen_string_literal: true

module Gitlab
  module Middleware
    # Another site can request a page with fetch, <img>, or <iframe>. It can't read the answer,
    # but can tell if it failed, which says whether its visitor has access. So such a request
    # is answered as if signed out. Links, forms, and CORS requests are not affected.
    #
    # Not under oc/: application.rb loads this before autoloading works, and defining the
    # OC module there would keep oc/lib/oc.rb from loading.
    class OCCrossSiteCookies
      SITES = %w[cross-site same-site].freeze
      EMBEDS = %w[embed frame iframe object].freeze

      def initialize(app)
        @app = app
      end

      def call(env)
        return @app.call(env) unless opaque?(env)

        env.delete('HTTP_COOKIE')
        status, headers, body = @app.call(env)
        # The new, signed-out session must not replace the visitor's own
        headers.keys.grep(/\Aset-cookie\z/i).each { |name| headers.delete(name) }

        [status, headers, body]
      end

      private

      def opaque?(env)
        SITES.include?(env['HTTP_SEC_FETCH_SITE']) &&
          (env['HTTP_SEC_FETCH_MODE'] == 'no-cors' || EMBEDS.include?(env['HTTP_SEC_FETCH_DEST']))
      end
    end
  end
end
