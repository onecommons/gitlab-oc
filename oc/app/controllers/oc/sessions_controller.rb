# frozen_string_literal: true

module OC
  module SessionsController
    extend ::Gitlab::Utils::Override

    # Clear-Site-Data "cache" makes Chrome wipe the origin's HTTP cache before
    # it follows the sign-out redirect, which stalls sign-out for seconds, and
    # the next sign-in downloads every asset again. A browser whose user chose
    # "Remember me" is taken to be their own and keeps its cache; any other,
    # perhaps shared, is wiped as upstream does.
    override :destroy
    def destroy
      # Read before super, which deletes the cookie.
      remembered = cookies[:remember_user_token].present?

      super

      headers['Clear-Site-Data'] = '"storage", "executionContexts", "clientHints"' if remembered
    end
  end
end
