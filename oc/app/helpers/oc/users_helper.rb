# frozen_string_literal: true

module OC
  module UsersHelper
    # OC Change #1000 -- the interface the profile's owner chose, in the words
    # the settings page uses.
    def oc_interface_text(user)
      user.external? ? _('Deploy applications') : _('Develop applications')
    end
  end
end
