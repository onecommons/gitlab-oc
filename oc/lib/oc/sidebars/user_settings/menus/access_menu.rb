# frozen_string_literal: true

module OC
  module Sidebars
    module UserSettings
      module Menus
        module AccessMenu
          extend ::Gitlab::Utils::Override

          override :configure_menu_items
          def configure_menu_items
            super

            insert_item_after(:applications, oc_wallet_menu_item) if oc_wallet_page?

            true
          end

          private

          def oc_wallet_page?
            ::OC::Gitlab::Auth::OAuth::Wallet.enabled? ||
              ::OC::Authn::WalletConnection.new(context.current_user).enrollment.present?
          end

          def oc_wallet_menu_item
            ::Sidebars::MenuItem.new(
              title: s_('AnonymousCredentials|Wallet'),
              link: oc_user_settings_wallet_path,
              active_routes: { controller: 'oc/user_settings/wallets' },
              item_id: :oc_wallet
            )
          end
        end
      end
    end
  end
end
