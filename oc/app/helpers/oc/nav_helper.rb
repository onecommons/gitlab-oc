# frozen_string_literal: true

module OC
  module NavHelper
    extend ::Gitlab::Utils::Override

    # Collapsed from the first paint, so the sidebar doesn't flash open; see
    # OC::PageLayoutHelper#overlay_super_sidebar.
    override :page_with_sidebar_class
    def page_with_sidebar_class
      return super unless overlay_super_sidebar?

      super | %w[page-with-super-sidebar-collapsed page-with-super-sidebar-overlay]
    end

    override :super_sidebar_loading_state_class
    def super_sidebar_loading_state_class
      return super unless overlay_super_sidebar?

      ''
    end

    # @return [Hash, nil] the `text` and `path` of the page above one of the
    #   fork's help pages, from the `parent:` in its front matter
    def oc_help_page_parent(path)
      file = Rails.root.join('oc', 'doc', "#{path}.md")
      return unless File.exist?(file)

      front_matter = File.read(file)[::HelpController::YAML_FRONT_MATTER_REGEXP]
      YAML.safe_load(front_matter)['parent'] if front_matter
    end

    # Marks the notes titled "Unfurl Cloud" with the fork's icon, so that readers
    # can tell them from the rest of an upstream page.
    def oc_help_callouts(html)
      return html unless html.include?('markdown-alert-title')

      doc = Nokogiri::HTML5.fragment(html)
      titles = doc.css('.markdown-alert-title').select { |title| title.text.strip == 'Unfurl Cloud' }
      return html if titles.empty?

      titles.each do |title|
        title.parent.add_class('oc-callout')
        title.prepend_child(image_tag('favicon.png', alt: '', lazy: false))
      end

      doc.to_html.html_safe # rubocop:disable Rails/OutputSafety -- already rendered and sanitized
    end
  end
end
