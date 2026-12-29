# frozen_string_literal: true

module Sidebars
  module Help
    module Menus
      class UserGuidesMenu < ::Sidebars::Menu
        override :configure_menu_items
        def configure_menu_items
          add_item(::Sidebars::MenuItem.new(
            title: _('Getting Started: AWS'),
            link: help_page_path('guides/getting_started_aws.md'),
            active_routes: {},
            item_id: :help_getting_started_aws
          ))
          add_item(::Sidebars::MenuItem.new(
            title: _('Getting Started: Google'),
            link: help_page_path('guides/getting_started_gcp.md'),
            active_routes: {},
            item_id: :help_getting_started_gcp
          ))
          add_item(::Sidebars::MenuItem.new(
            title: _('Getting Started: Azure'),
            link: help_page_path('guides/getting_started_azure.md'),
            active_routes: {},
            item_id: :help_getting_started_azure
          ))
          add_item(::Sidebars::MenuItem.new(
            title: _('Getting Started: DigitalOcean'),
            link: help_page_path('guides/getting_started_digitalocean.md'),
            active_routes: {},
            item_id: :help_getting_started_digitalocean
          ))
          add_item(::Sidebars::MenuItem.new(
            title: _('Getting Started: Kubernetes'),
            link: help_page_path('guides/getting_started_kubernetes.md'),
            active_routes: {},
            item_id: :help_getting_started_kubernetes
          ))
          add_item(::Sidebars::MenuItem.new(
            title: _('Getting Started: Self-hosted'),
            link: help_page_path('guides/getting_started_self_hosted.md'),
            active_routes: {},
            item_id: :help_getting_started_self_hosted
          ))
        end

        override :title
        def title
          _('User Guides')
        end

        override :sprite_icon
        def sprite_icon
          'book'
        end

        override :active_routes
        def active_routes
          { path: ['help#index', 'help#show'] }
        end
      end
    end
  end
end
