# encoding: UTF-8
module GG
  module ABFSelector
    # Cho phép gọi qua GG::ABFSelector.method_name
    extend self

    # ---- ABF attribute helpers ----
    def abf_board_index(e)
      return nil unless e && e.valid?
      v = e.get_attribute('ABF', 'board-index')
      return nil if v.nil?
      Integer(v) rescue (v.respond_to?(:to_f) ? v.to_f.round : nil)
    end

    def abf_is_board?(e)
      return false unless e && e.valid?
      v = e.get_attribute('ABF', 'is-board')
      v == true || v.to_s.downcase == 'true'
    end

    def abf_is_bottom_face?(e)
      return false unless e && e.valid?
      v = e.get_attribute('ABF', 'is-bottom-face')
      v == true || v.to_s.downcase == 'true'
    end

    def abf_is_nesting_root?(e)
      return false unless e && e.valid?
      v = e.get_attribute('ABF', 'is-nesting-root')
      v == true || v.to_s.downcase == 'true'
    end

    def faces_count(e)
      return 0 unless e && e.valid?
      ents =
        if e.is_a?(Sketchup::ComponentInstance) then e.definition.entities
        elsif e.is_a?(Sketchup::Group)          then e.entities
        end
      return 0 unless ents
      ents.grep(Sketchup::Face).length
    end

    def is_clone?(e)
      return false unless e && e.valid?
      e.get_attribute(META_DICT, 'is_clone') == true
    end

    # ---- Traverse giữ world_T ----
    def traverse_with_world_t(entities, t_acc = Geom::Transformation.new, &block)
      entities.each do |e|
        next unless e.valid?
        if e.is_a?(Sketchup::ComponentInstance) || e.is_a?(Sketchup::Group)
          t_here = t_acc * e.transformation
          yield e, t_here
          begin
            child = e.is_a?(Sketchup::ComponentInstance) ? e.definition.entities : e.entities
            traverse_with_world_t(child, t_here, &block)
          rescue => ex
            dbg("traverse child error: #{ex}") if respond_to?(:dbg)
          end
        else
          yield e, t_acc
        end
      end
    end

    def find_nesting_root_with_t
      m = Sketchup.active_model
      out = nil
      traverse_with_world_t(m.entities, Geom::Transformation.new) do |e, t|
        if (e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)) && abf_is_nesting_root?(e)
          out = [e, t]
          break
        end
      end
      out
    end

    # ---- RMB helpers: tìm entity theo PID, gom dữ liệu selection ----
    def find_by_pid(pid)
      return nil unless pid
      m = Sketchup.active_model
      return nil unless m && m.respond_to?(:find_entity_by_persistent_id)
      m.find_entity_by_persistent_id(pid) rescue nil
    end

    # Trả về [idxs, originals]
    # idxs: mảng board-index từ selection (clone/original/overlay)
    # originals: mảng entity gốc map từ clone/overlay (fallback khi không có index)
    def extract_from_selection(sel)
      idxs = []
      originals = []

      sel.each do |e|
        next unless e && e.valid?

        # index trực tiếp nếu có
        bi = abf_board_index(e) rescue nil
        idxs << bi if bi

        # overlay -> clone -> original
        if e.get_attribute(META_DICT, 'is_overlay') == true
          pid_clone = e.get_attribute(META_DICT, 'for_clone_pid')
          clone = find_by_pid(pid_clone)
          if clone && clone.valid?
            bi2 = abf_board_index(clone) rescue nil
            idxs << bi2 if bi2
            pid_orig = clone.get_attribute(META_DICT, 'orig_pid')
            org = find_by_pid(pid_orig)
            originals << org if org && org.valid?
          end
        end

        # clone -> original
        if e.get_attribute(META_DICT, 'is_clone') == true
          bi3 = abf_board_index(e) rescue nil
          idxs << bi3 if bi3
          pid_orig = e.get_attribute(META_DICT, 'orig_pid')
          org = find_by_pid(pid_orig)
          originals << org if org && org.valid?
        end
      end

      idxs.compact!.uniq! rescue nil
      originals.compact!.uniq! rescue nil
      [idxs || [], originals || []]
    end
  end
end
