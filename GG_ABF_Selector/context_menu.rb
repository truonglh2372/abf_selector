# encoding: UTF-8
module GG
  module ABFSelector
    unless @context_menu_added
      UI.add_context_menu_handler do |menu|
        m = Sketchup.active_model
        sel = m ? m.selection : nil
        next if sel.nil? || sel.empty?

        # Lấy dữ liệu từ selection qua helpers (đã là module methods)
        idxs, originals = GG::ABFSelector.extract_from_selection(sel)
        next if idxs.empty? && originals.empty?

        allow, _t, reason = GG::ABFSelector.allow_run_by_time_guard
        unless allow
          menu.add_item('Cannot run (time-guard)') { UI.messagebox("Không thể tiếp tục: #{reason}."); m.select_tool(nil) }
          next
        end

        # -------- Find board --------
				menu.add_item('Find board') do
					begin
						m.start_operation('Find boards (faces >= 5)', true)
						found = []
						GG::ABFSelector.traverse_with_world_t(m.entities) do |e, _t|
							next unless e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)
							next if GG::ABFSelector.is_clone?(e)
							next if e.get_attribute(META_DICT, 'is_overlay') == true
							bi = GG::ABFSelector.abf_board_index(e)
							next unless bi && idxs.include?(bi)
							next unless GG::ABFSelector.faces_count(e) >= 5
							found << e
						end
						sel.clear; sel.add(found) unless found.empty?
						m.commit_operation
						m.select_tool(nil) if GG::ABFSelector.deactivate_after_find?
					rescue => ex
						m.abort_operation
						GG::ABFSelector.dbg("Find board error: #{ex}") if GG::ABFSelector.respond_to?(:dbg)
					end
				end


        # -------- Find relative objects --------
        menu.add_item('Find relative objects') do
          begin
            m.start_operation('Find relatives', true)
            found = []

            if !idxs.empty?
              GG::ABFSelector.traverse_with_world_t(m.entities) do |e, _t|
								next unless e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)
                next if GG::ABFSelector.is_clone?(e) || e.get_attribute(META_DICT, 'is_overlay') == true
                bi = GG::ABFSelector.abf_board_index(e)
                found << e if bi && idxs.include?(bi)
              end
            elsif !originals.empty?
              originals.each { |org| found << org if org.valid? }
            end

            sel.clear; sel.add(found) unless found.empty?
            m.commit_operation
          rescue => ex
            m.abort_operation
            GG::ABFSelector.dbg("Find relatives error: #{ex}") if GG::ABFSelector.respond_to?(:dbg)
          ensure
            m.select_tool(nil) if GG::ABFSelector.deactivate_after_find?
          end
        end
      end
      @context_menu_added = true
    end
  end
end
