# encoding: UTF-8
# GG_ABF Selector — v1.8.0 loader (rbc-first)

require 'sketchup.rb'

module GG
  module ABFSelector
    MENU_CMD_NAME = 'GG ABF Selector'.freeze

    LOADER_DIR   = File.dirname(__FILE__)
    SUBDIR_NAME  = 'GG_ABF_Selector'
    SUBDIR_PATH  = File.join(LOADER_DIR, SUBDIR_NAME)

    CHILDREN = %w[
      constants
      prefs
      helpers
      color_dialog
      hud
      tool
      context_menu
    ].freeze

    # --- NEW: load .rbc first, fallback to .rb ---
    def self.safe_require_children!
      ver = RUBY_VERSION.split('.')[0,2].join('.') # "2.7","3.2","3.4"
      rbc_dir = File.join(LOADER_DIR, 'rbc', ver)

      base_paths = []
      base_paths << SUBDIR_PATH if Dir.exist?(SUBDIR_PATH)
      base_paths << LOADER_DIR

      CHILDREN.each do |name|
        # 1) thử .rbc trước
        rbc_path = File.join(rbc_dir, "#{name}.rbc")
        if File.exist?(rbc_path)
          begin
            bin = File.binread(rbc_path)
            RubyVM::InstructionSequence.load_from_binary(bin).eval
            next
          rescue RuntimeError => e
            # version/platform mismatch -> rbc này không dùng được, rơi xuống .rb
            warn "[GG_ABF loader] .rbc mismatch for #{name}: #{e.message}; fallback to .rb"
          rescue => e
            warn "[GG_ABF loader] .rbc error for #{name}: #{e.class}: #{e.message}; fallback to .rb"
          end
        end

        # 2) fallback: require .rb từ các base_paths
        loaded = false
        base_paths.each do |base|
          rb_path = File.join(base, "#{name}.rb")
          if File.exist?(rb_path)
            require rb_path
            loaded = true
            break
          end
        end

        unless loaded
          UI.messagebox("GG ABF Selector: thiếu '#{name}.rb'. Hãy đặt file trong '#{SUBDIR_NAME}' hoặc cùng thư mục loader.")
          raise LoadError, "Missing dependency: #{name}.rb"
        end
      end
    end

    safe_require_children!

    # --- UI đăng ký giữ nguyên ---
    unless @ui_built
      icon_dir = File.join(LOADER_DIR, 'icons')
      icon16 = File.join(icon_dir, 'gg_abf_selector_icon_16.png')
      icon24 = File.join(icon_dir, 'gg_abf_selector_icon_24.png')
      icon16 = nil unless File.exist?(icon16)
      icon24 = nil unless File.exist?(icon24)

      cmd = UI::Command.new(MENU_CMD_NAME) do
        Sketchup.active_model.select_tool(GG::ABFSelector::Tool.new)
      end
      cmd.tooltip = MENU_CMD_NAME
      cmd.status_bar_text = 'RMB: Find board/relatives from ABF nesting board'
      cmd.small_icon = icon16 if icon16
      cmd.large_icon = icon24 if icon24

      UI.menu('Plugins').add_item(cmd)
      tb = UI::Toolbar.new('GG ABF Selector')
      tb.add_item(cmd)
      tb.show

      @ui_built = true
    end
  end
end
