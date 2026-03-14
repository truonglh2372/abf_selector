# encoding: UTF-8
module GG
  module ABFSelector
    class Tool
      include GG::ABFSelector
			
			def log_cam(msg)
				t = Time.now.strftime('%H:%M:%S.%L')
				puts "[GG_ABF][CAM] #{t} | #{msg}"
			rescue
			end

      def activate
        @dragging = false
        @start = @last = nil

        @created_clones   = []
        @session_clones   = []
        @created_overlays = []
        @session_overlays = []

        @btn_rect = @sw_overlay_rect = nil
        @alpha_rect = nil
        @hover_btn = @hover_sw_overlay = false

        # HUD buttons (new)
        @auto_btn_rect = nil
        @hover_auto_btn = false
        @btn_find_board_rect = nil
        @btn_find_rel_rect   = nil
        @hover_find_board = @hover_find_rel = false

        @drag_alpha = false
        @auto_busy = false

        allow, _t, reason = allow_run_by_time_guard
        unless allow
          UI.messagebox("GG ABF Selector sẽ thoát: #{reason}.")
          Sketchup.active_model.select_tool(nil)
          return
        end
        ensure_transparency_display!
        Sketchup.set_status_text("HUD: Auto / Overlay / Opacity / Find Board / Find Relatives", SB_PROMPT)

        log_cam("activate: begin")

				spawn_all_clones_and_overlays!
				log_cam("activate: spawned clones=#{@session_clones&.size || 0} overlays=#{@session_overlays&.size || 0}")

				# Đợi để entities cập nhật xong, rồi mới lấy bbox
				UI.start_timer(0.10) do
					bb = clones_bounding_box
					if bb
						c = bb.center; d = bb.diagonal.to_mm
						log_cam("activate: clones BB center=(#{c.x.to_mm.round(1)}, #{c.y.to_mm.round(1)}, #{c.z.to_mm.round(1)}), diag=#{d.round(1)}mm")
						go_top_and_zoom_to_bb(bb, padding_factor: 5, max_back_ratio: 5)
					else
						log_cam("activate: clones_bounding_box=nil → SKIP zoom (chưa spawn xong? không có clone?)")
					end
				end

        # Selection observer cho Auto: Relatives
        @sel_ob ||= Class.new(Sketchup::SelectionObserver) do
          def initialize(tool); @tool = tool; end
          def onSelectionBulkChange(sel); @tool&.auto_find_from_selection(sel); end
          def onSelectionAdded(sel, entity); @tool&.auto_find_from_selection(sel); end
          def onSelectionRemoved(sel, entity); @tool&.auto_find_from_selection(sel); end
          def onSelectionCleared(sel); @tool&.auto_find_from_selection(sel); end
        end.new(self)
        Sketchup.active_model.selection.add_observer(@sel_ob) rescue nil

        Sketchup.active_model.active_view.invalidate
      end

      def deactivate(view)
        begin
          Sketchup.active_model.selection.remove_observer(@sel_ob) if @sel_ob
        rescue; end
        cleanup_clones_list
        cleanup_clones_attribute
        cleanup_overlays_list
        cleanup_overlays_attribute
        view.invalidate
      rescue
      end

			# Zoom ôm trọn bbox rồi "lùi" ra chút để thoáng khung. Giữ nguyên projection.
			def zoom_to_bb_with_padding(bb, padding_factor: 1.20)
				return unless bb
				v = Sketchup.active_model.active_view
				return unless v

				pts = bb_points(bb)
				return if pts.empty?

				UI.start_timer(0.0) do
					begin
						v.zoom(pts)
					rescue TypeError
						zoom_bb_fallback_entity!(bb, padding_factor: padding_factor)
						next
					end
				end

				UI.start_timer(0.0) do
					begin
						v.zoom(pts)
						dolly_back(v, padding_factor)
					rescue TypeError
						zoom_bb_fallback_entity!(bb, padding_factor: padding_factor)
					end
				end
			end

      # ====== Spawn ======
      def spawn_all_clones_and_overlays!
        model = Sketchup.active_model
        root, troot = find_nesting_root_with_t
        return unless root

        model.start_operation('GG ABF Selector: spawn clones + overlays', true)
        begin
          ents = root.is_a?(Sketchup::ComponentInstance) ? root.definition.entities : root.entities
          count = 0
          traverse_with_world_t(ents, troot) do |e, t_here|
            next unless (abf_is_board?(e) || abf_is_bottom_face?(e))
            inst = spawn_clone_instance(model.entities, e, t_here)
            if inst
              @created_clones << (inst.respond_to?(:persistent_id) ? inst.persistent_id : nil)
              @session_clones << inst
              create_overlay_world_z_for_instance(inst)
              count += 1
            end
          end
          recolor_all_overlays!
          model.commit_operation
          dbg("Spawned #{count} clones + overlays")
        rescue => ex
          model.abort_operation
          dbg("spawn_all error: #{ex}")
        end
      end

      def copy_abf_attributes(src, dst)
        dicts = src.attribute_dictionaries
        return unless dicts
        abf = dicts['ABF']; return unless abf
        abf.each { |k, v| dst.set_attribute('ABF', k, v) }
      rescue
      end

      def spawn_clone_instance(target_ents, board_like, world_T)
        defn =
          if board_like.is_a?(Sketchup::ComponentInstance)
            board_like.definition
          elsif board_like.is_a?(Sketchup::Group)
            board_like.entities.parent
          else
            return nil
          end
        inst = target_ents.add_instance(defn, world_T)
        inst.casts_shadows    = false if inst.respond_to?(:casts_shadows=)
        inst.receives_shadows = false if inst.respond_to?(:receives_shadows=)
        copy_abf_attributes(board_like, inst)
        inst.set_attribute(META_DICT, 'is_clone', true)
        inst.set_attribute(META_DICT, 'orig_pid', board_like.persistent_id)
        inst
      rescue => ex
        dbg("spawn_clone_instance error: #{ex}"); nil
      end

      def create_overlay_world_z_for_instance(inst)
        bb = inst.bounds
        min = bb.min; max = bb.max
        eps = 0.1.mm
        x0, x1 = min.x, max.x
        y0, y1 = min.y, max.y
        x0,x1 = (cx=(x0+x1)/2.0; [cx-eps, cx+eps]) if (x1-x0).abs < eps
        y0,y1 = (cy=(y0+y1)/2.0; [cy-eps, cy+eps]) if (y1-y0).abs < eps

        z = -1.mm
        pts = [Geom::Point3d.new(x0,y0,z), Geom::Point3d.new(x1,y0,z),
               Geom::Point3d.new(x1,y1,z), Geom::Point3d.new(x0,y1,z)]
        g = Sketchup.active_model.entities.add_group
        f = g.entities.add_face(pts)
        return unless f
        f.reverse! if f.normal.z < 0 rescue nil

        mat = overlay_material!
        f.material      = mat
        f.back_material = mat

        g.set_attribute(META_DICT, 'is_overlay', true)
        g.set_attribute(META_DICT, 'for_clone_pid', (inst.respond_to?(:persistent_id) ? inst.persistent_id : nil))
        @created_overlays << (g.respond_to?(:persistent_id) ? g.persistent_id : nil)
        @session_overlays << g
      rescue => ex
        dbg("create_overlay error: #{ex}")
      end

      def recolor_all_overlays!
        ensure_transparency_display!
        mat = overlay_material!
        Sketchup.active_model.entities.each do |e|
          next unless e.is_a?(Sketchup::Group)
          next unless e.get_attribute(META_DICT, 'is_overlay') == true
          e.entities.grep(Sketchup::Face).each do |f|
            f.material      = mat
            f.back_material = mat
          end
        end
      rescue => ex
        dbg("recolor overlays error: #{ex}")
      end

      # ====== Camera helpers (Top + zoom-fit, không đổi projection) ======
      def clones_bounding_box
				list = (@session_clones && !@session_clones.empty?) ? @session_clones : begin
					a = []
					Sketchup.active_model.entities.each do |e|
						next unless e.is_a?(Sketchup::ComponentInstance) || e.is_a?(Sketchup::Group)
						a << e if GG::ABFSelector.is_clone?(e) rescue nil
					end
					a
				end
				log_cam("clones_bounding_box: list.size=#{list.size}")

				return nil if list.empty?

				bb = Geom::BoundingBox.new
				list.each { |e| bb.add(e.bounds) if e && e.valid? }
				diag = (bb.diagonal.to_f rescue 0.0)
				if diag <= 0.0
					log_cam("clones_bounding_box: diag<=0 → nil")
					return nil
				end
				c = bb.center
				log_cam("clones_bounding_box: center=(#{c.x.to_mm.round(1)}, #{c.y.to_mm.round(1)}, #{c.z.to_mm.round(1)}), diag=#{diag.to_mm.round(1)}mm")
				bb
			end


      def dolly_back(view, factor)
				return unless factor && factor.to_f > 1.0
				cam = view.camera
				eye    = cam.eye
				target = cam.target
				up     = cam.up

				# vector từ target -> eye
				dir = eye - target rescue nil
				len = (dir && dir.respond_to?(:length)) ? dir.length.to_f : 0.0

				# unit vector an toàn
				unit =
					if len > 1.0e-9
						begin
							u = dir.normalize
							(u && u.respond_to?(:x)) ? u : Geom::Vector3d.new(0,0,1)
						rescue
							Geom::Vector3d.new(0,0,1)
						end
					else
						Geom::Vector3d.new(0,0,1)
					end

				base   = (len > 1.0e-9) ? len : 1.0
				scalar = base * factor.to_f

				# ✳️ scale thủ công, tránh dùng toán tử *
				scaled = Geom::Vector3d.new(unit.x * scalar, unit.y * scalar, unit.z * scalar)

				new_eye = target + scaled
				cam.set(new_eye, target, up)
			end

			def go_top_and_zoom_to_bb(bb, padding_factor: 5, max_back_ratio: 5)
				return unless bb
				v   = Sketchup.active_model.active_view
				cam = v.camera

				center    = bb.center
				base_dist = [bb.diagonal.to_f, 1.m].max

				# Top: eye ở +Z nhìn xuống (giữ Perspective)
				eye    = Geom::Point3d.new(center.x, center.y, center.z + base_dist)
				target = Geom::Point3d.new(center.x, center.y, center.z)
				up     = Geom::Vector3d.new(0, 1, 0)
				cam.set(eye, target, up)

				# ---- Zoom bằng BOUNDING BOX trực tiếp (ổn định hơn mảng points) ----
				begin
					v.zoom(bb)
				rescue
					return zoom_bb_fallback_entity!(bb, padding_factor: padding_factor, max_back_ratio: max_back_ratio)
				end

				# Lùi rất nhẹ, có giới hạn, để đừng “bay” quá xa
				dolly_back_limited(v, factor: padding_factor, bb_diag: bb.diagonal.to_f, max_back_ratio: max_back_ratio)
			end


      def go_top_and_zoom_to_clones
        bb = clones_bounding_box
        go_top_and_zoom_to_bb(bb)
      end
			
			# Lùi camera nhưng KHÔNG vượt quá giới hạn dựa trên đường chéo bbox
			def dolly_back_limited(view, factor:, bb_diag:, max_back_ratio:)
				return unless factor && factor.to_f > 1.0
				cam = view.camera
				eye, target, up = cam.eye, cam.target, cam.up
				dir = eye - target rescue nil
				len = (dir && dir.respond_to?(:length)) ? dir.length.to_f : 0.0

				unit =
					if len > 1.0e-9
						begin
							u = dir.normalize
							(u && u.respond_to?(:x)) ? u : Geom::Vector3d.new(0,0,1)
						rescue
							Geom::Vector3d.new(0,0,1)
						end
					else
						Geom::Vector3d.new(0,0,1)
					end

				base      = (len > 1.0e-9) ? len : 1.0
				desired   = base * factor.to_f
				max_allow = [bb_diag.to_f, 1.m].max * max_back_ratio.to_f
				new_len   = [[desired, max_allow].min, base].max

				scaled = Geom::Vector3d.new(unit.x * new_len, unit.y * new_len, unit.z * new_len)
				cam.set(target + scaled, target, up)
				log_cam("dolly_back_limited: base=#{base.to_mm.round(1)}mm → new_len=#{new_len.to_mm.round(1)}mm (factor=#{factor}, max_back_ratio=#{max_back_ratio})")
			end

			def bb_points(bb)
				return [] unless bb
				min, max = bb.min, bb.max
				[
					min,
					Geom::Point3d.new(max.x,min.y,min.z),
					Geom::Point3d.new(max.x,max.y,min.z),
					Geom::Point3d.new(min.x,max.y,min.z),
					Geom::Point3d.new(min.x,min.y,max.z),
					Geom::Point3d.new(max.x,min.y,max.z),
					max,
					Geom::Point3d.new(min.x,max.y,max.z)
				]
			end


			def entities_bounding_box(ents)
				ents = Array(ents).compact.select { |e| e && e.valid? }
				log_cam("entities_bounding_box: ents.size=#{ents.size}")
				return nil if ents.empty?
				bb = Geom::BoundingBox.new
				ents.each { |e| bb.add(e.bounds) }
				diag = (bb.diagonal.to_f rescue 0.0)
				if diag <= 0.0
					log_cam("entities_bounding_box: diag<=0 → nil")
					return nil
				end
				c = bb.center
				log_cam("entities_bounding_box: center=(#{c.x.to_mm.round(1)}, #{c.y.to_mm.round(1)}, #{c.z.to_mm.round(1)}), diag=#{diag.to_mm.round(1)}mm")
				bb
			end


			# Zoom bằng entity tạm khi zoom(points) có TypeError
			def zoom_bb_fallback_entity!(bb, padding_factor: 5, max_back_ratio: 5)
				v   = Sketchup.active_model.active_view
				mod = Sketchup.active_model
				z   = (bb.min.z + bb.max.z) * 0.5
				p1  = Geom::Point3d.new(bb.min.x, bb.min.y, z)
				p2  = Geom::Point3d.new(bb.max.x, bb.min.y, z)
				p3  = Geom::Point3d.new(bb.max.x, bb.max.y, z)
				p4  = Geom::Point3d.new(bb.min.x, bb.max.y, z)

				g = mod.active_entities.add_group
				f = g.entities.add_face(p1, p2, p3, p4)
				f.reverse! if f && f.normal.z < 0 rescue nil
				g.hidden = true; g.locked = true

				begin
					v.zoom(g)
					# --- “Chốt” lại camera đúng tâm bbox sau zoom(g) ---
					cam    = v.camera
					center = bb.center
					up     = cam.up
					dist   = (cam.eye - cam.target).length
					dir    = (cam.eye - cam.target).normalize rescue Geom::Vector3d.new(0,0,1)
					cam.set(center + Geom::Vector3d.new(dir.x*dist, dir.y*dist, dir.z*dist), center, up)

					dolly_back_limited(v, factor: padding_factor, bb_diag: bb.diagonal.to_f, max_back_ratio: max_back_ratio)
				ensure
					g.erase! if g.valid?
				end
			end
			
			# Lùi theo hướng nhìn, đảm bảo tối thiểu theo tỉ lệ bbox, có giới hạn trần
			def dolly_back_by_bbox(view, bb_diag:, add_ratio:, min_ratio:, max_back_ratio:)
				cam    = view.camera
				eye    = cam.eye
				target = cam.target
				up     = cam.up

				# hướng nhìn (eye -> target). Muốn lùi thì đi NGƯỢC hướng này
				fwd = cam.direction # Vector3d đơn vị
				back = Geom::Vector3d.new(-fwd.x, -fwd.y, -fwd.z)

				cur_len   = (eye - target).length.to_f
				bb_diag   = bb_diag.to_f
				add_dist  = bb_diag * add_ratio.to_f        # thêm bấy nhiêu lần diag
				min_dist  = bb_diag * min_ratio.to_f        # tối thiểu phải xa cỡ này
				max_dist  = bb_diag * max_back_ratio.to_f   # không vượt quá trần

				desired   = [cur_len + add_dist, min_dist].max
				desired   = [desired, max_dist].min

				new_eye = target.offset(back, desired)
				cam.set(new_eye, target, up)
			end

			# FRONT view + zoom-fit (không đổi projection), zoom vừa đủ
			def go_front_and_zoom_to_bb(bb, padding_factor: 5, max_back_ratio: 5)
				return unless bb
				v   = Sketchup.active_model.active_view
				cam = v.camera

				center    = bb.center
				base_dist = [bb.diagonal.to_f, 1.m].max

				# FRONT: eye ở -Y nhìn về +Y
				eye    = Geom::Point3d.new(center.x, center.y - base_dist, center.z)
				target = Geom::Point3d.new(center.x, center.y, center.z)
				up     = Geom::Vector3d.new(0, 0, 1)
				cam.set(eye, target, up)

				# Zoom gọn bằng bbox (ổn định hơn mảng points)
				begin
					v.zoom(bb)
				rescue
					return zoom_bb_fallback_entity!(bb, padding_factor: padding_factor, max_back_ratio: max_back_ratio)
				end

				# ⬇️ LÙI RA XA HƠN "MỘT CHÚT" THEO KÍCH THƯỚC BBOX
				# - add_ratio: thêm ~8% đường chéo bbox
				# - min_ratio: nếu đang quá sát, đặt tối thiểu ~0.35×diag
				# - max_back_ratio: trần tối đa (ví dụ 1.20×diag)
				dolly_back_by_bbox(
					v,
					bb_diag: bb.diagonal.to_f,
					add_ratio: 0.12,      # bạn có thể tăng 0.10, 0.12 nếu muốn xa hơn
					min_ratio: 1,      # đảm bảo không sát mặt
					max_back_ratio: max_back_ratio # 1.20 theo tham số gọi
				)
			end

			def go_front_and_zoom_to_entities(found, padding_factor: 5, max_back_ratio: 5)
				found = Array(found).compact
				log_cam("go_front_and_zoom_to_entities: found.count=#{found.size}")
				return if found.empty?
				bb = entities_bounding_box(found)
				if bb
					c = bb.center; d = bb.diagonal.to_mm
					log_cam("..bb center=(#{c.x.to_mm.round(1)}, #{c.y.to_mm.round(1)}, #{c.z.to_mm.round(1)}), diag=#{d.round(1)}mm")
					go_front_and_zoom_to_bb(bb, padding_factor: padding_factor, max_back_ratio: max_back_ratio)
				else
					log_cam("..bb=nil → skip zoom")
				end
			end

      # ====== Mouse ======
      def onLButtonDown(_flags, x, y, view)
        if hit?(@btn_rect, x, y)
          toggle_auto(view); return
        end
        if hit?(@auto_btn_rect, x, y)
          cycle_auto_mode; view.invalidate; return
        end
        if hit?(@btn_find_board_rect, x, y)
          run_find_board_from_selection; view.invalidate; return
        end
        if hit?(@btn_find_rel_rect, x, y)
          run_find_relatives_from_selection; view.invalidate; return
        end
        if hit?(@sw_overlay_rect, x, y)
          pick_color_overlay; view.invalidate; return
        end
        if in_slider?(x, y)
          @drag_alpha = true
          update_alpha_from_x(x)
          view.invalidate
          return
        end

        # Begin marquee
        @dragging = true
        @start = Geom::Point3d.new(x, y, 0)
        @last  = @start.clone
        view.lock_inference
      end

      def onMouseMove(_flags, x, y, view)
        @hover_btn        = hit?(@btn_rect, x, y)
        @hover_auto_btn   = hit?(@auto_btn_rect, x, y)
        @hover_find_board = hit?(@btn_find_board_rect, x, y)
        @hover_find_rel   = hit?(@btn_find_rel_rect, x, y)
        @hover_sw_overlay = hit?(@sw_overlay_rect, x, y)

        if @drag_alpha
          update_alpha_from_x(x)
          view.invalidate
          return
        end

        if @dragging && @start
          @last = Geom::Point3d.new(x, y, 0)
        end
        view.invalidate
      end

      def onLButtonUp(flags, x, y, view)
				if @drag_alpha
					@drag_alpha = false
					view.invalidate
					return
				end

				model = Sketchup.active_model
				sel   = model.selection

				begin
					if @dragging && @start
						# Rect-pick clones
						targets = rect_pick_clones(model.active_view, @start.x, @start.y, x, y)
						if targets.empty?
							# fallback: dùng pick_helper khi rect rất nhỏ
							ph = model.active_view.pick_helper
							begin
								ph.do_rectpick(@start.x.to_i, @start.y.to_i, x.to_i, y.to_i)
							rescue
								cx = ((@start.x + x) * 0.5).to_i
								cy = ((@start.y + y) * 0.5).to_i
								ph.do_pick(cx, cy, 64)
							end
							targets = picked_clone_containers(ph)
						end
						apply_selection(sel, targets, flags)
					else
						# Point-pick 1 clone
						ph = model.active_view.pick_helper
						ph.do_pick(x, y)
						target = first_clone_container(ph)
						apply_selection(sel, [target], flags) if target
					end
				rescue => ex
					dbg("onLButtonUp pick error: #{ex}") if respond_to?(:dbg)
				ensure
					@dragging = false
					@start = nil
					view.invalidate
				end
			end

      def onViewChanged(view)
        view.invalidate
      end

      # ====== Draw ======
      def draw(view)
        # 1) Marquee
        if @dragging && @start && @last
          r,g,b = FIXED_MARQUEE_RGB
          view.drawing_color = Sketchup::Color.new(r,g,b,160)
          p1 = Geom::Point3d.new(@start.x, @start.y, 0)
          p2 = Geom::Point3d.new(@last.x,  @start.y, 0)
          p3 = Geom::Point3d.new(@last.x,  @last.y,  0)
          p4 = Geom::Point3d.new(@start.x, @last.y,  0)
          view.line_width = 1
          view.draw2d(GL_LINE_LOOP, p1,p2,p3,p4)
          view.drawing_color = Sketchup::Color.new(r,g,b,40)
          view.draw2d(GL_QUADS, p1,p2,p3,p4)
        end

        # 2) HUD
        draw_hud_line(view)
      end

      def draw_hud_line(view)
				x = PAD; y = PAD

				# Auto-deact (chữ)
				label = "Auto-deact: #{deactivate_after_find? ? 'ON' : 'OFF'}"
				w = (label.length * 7) + 16
				@btn_rect = [x, y, x + w, y + BTN_H]
				HUD.draw_button(view, @btn_rect, hover: @hover_btn, text: label)
				x += w + COL_GAP

				# Auto: Off / Relatives (chữ)
				label_auto = (auto_find_mode == 'rel' ? 'Auto: Relatives' : 'Auto: Off')
				w2 = (label_auto.length * 7) + 16
				@auto_btn_rect = [x, y, x + w2, y + BTN_H]
				HUD.draw_button(view, @auto_btn_rect, hover: @hover_auto_btn, text: label_auto)
				x += w2 + COL_GAP

				# NEW: Icon 16x16 Find Board
				@btn_find_board_rect = [x, y + (BTN_H-ICON)/2, x + ICON, y + (BTN_H-ICON)/2 + ICON]
				HUD.draw_icon_button(view, @btn_find_board_rect, hover: @hover_find_board, glyph: :board)
				x += ICON + COL_GAP

				# NEW: Icon 16x16 Find Relatives
				@btn_find_rel_rect = [x, y + (BTN_H-ICON)/2, x + ICON, y + (BTN_H-ICON)/2 + ICON]
				HUD.draw_icon_button(view, @btn_find_rel_rect, hover: @hover_find_rel, glyph: :rel)
				x += ICON + COL_GAP

				# Overlay swatch
				HUD.draw_label(view, x, y+6, 'Overlay')
				@sw_overlay_rect = [x + 64, y+3, x + 64 + SW_W, y+3 + SW_H]
				HUD.draw_swatch(view, @sw_overlay_rect, overlay_rgb)
				x += 64 + SW_W + COL_GAP

				# Opacity slider
				HUD.draw_label(view, x, y+6, "Opacity #{overlay_alpha_pct}%")
				@alpha_rect = [x + 70, y + (BTN_H/2 - SL_H/2), x + 70 + SL_W, y + (BTN_H/2 - SL_H/2) + SL_H]
				HUD.draw_slider(view, @alpha_rect, overlay_alpha_pct)
			end

      # ====== HUD actions ======
      def toggle_auto(view)
        toggle_deactivate_after_find
        view.invalidate
      end

      def cycle_auto_mode
        m = auto_find_mode
        m = (m == 'off' ? 'rel' : 'off')
        set_auto_find_mode(m)
        auto_find_from_selection(Sketchup.active_model.selection)
      end

      def pick_color_overlay
        ColorDialog.open(:overlay, overlay_rgb) do |rgb|
          set_overlay_rgb(rgb)   # persist
          recolor_all_overlays!  # apply ngay
        end
      end

      def in_slider?(x, y)
        return false unless @alpha_rect
        x0,y0,x1,y1 = @alpha_rect
        ymid = (y0+y1)/2.0
        (x >= x0 && x <= x1 && (y - ymid).abs <= 10)
      end

      def update_alpha_from_x(x)
        return unless @alpha_rect
        x0, _y0, x1, _y1 = @alpha_rect
        t = [[(x - x0) / (x1 - x0).to_f, 0.0].max, 1.0].min
        pct = (t * 100).round
        set_overlay_alpha_pct(pct)  # persist
        recolor_all_overlays!       # apply
      end

      # ====== Auto-find (Relatives only) ======
      def auto_find_from_selection(sel)
        return if @auto_busy
        return unless auto_find_mode == 'rel'
        return if sel.nil? || sel.empty?

        idxs, _originals = GG::ABFSelector.extract_from_selection(sel)
        return if idxs.empty?

        @auto_busy = true
        m = Sketchup.active_model
        begin
          found = []
          GG::ABFSelector.traverse_with_world_t(m.entities) do |e, _t|
            next if GG::ABFSelector.is_clone?(e) || e.get_attribute(META_DICT, 'is_overlay') == true
            bi = GG::ABFSelector.abf_board_index(e)
            found << e if bi && idxs.include?(bi)
          end
          m.selection.clear
          m.selection.add(found) unless found.empty?
        ensure
          @auto_busy = false
        end
      rescue => ex
        @auto_busy = false
        GG::ABFSelector.dbg("auto_find error: #{ex}") if GG::ABFSelector.respond_to?(:dbg)
      end

      # ====== HUD Find handlers ======
      def run_find_board_from_selection
				m = Sketchup.active_model
				sel = m.selection
				idxs, _ = GG::ABFSelector.extract_from_selection(sel)
				return if idxs.nil? || idxs.empty?

				found = []
				m.start_operation('Find boards', true)
				GG::ABFSelector.traverse_with_world_t(m.entities) do |e, _t|
					next unless e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)
					next if GG::ABFSelector.is_clone?(e)
					next if e.get_attribute(META_DICT, 'is_overlay') == true
					bi = GG::ABFSelector.abf_board_index(e)
					next unless bi && idxs.include?(bi)
					next unless GG::ABFSelector.faces_count(e) >= 5  # board: faces >= 5
					found << e
				end
				sel.clear
				sel.add(found) unless found.empty?
				m.commit_operation

				log_cam("FindBoard: found.count=#{found.size}")
				if found.empty?
					log_cam("FindBoard: no result → skip zoom")
				else
					go_front_and_zoom_to_entities(found, padding_factor: 5, max_back_ratio: 5)
				end
			end

      def run_find_relatives_from_selection
        m = Sketchup.active_model
        sel = m.selection
        idxs, _originals = GG::ABFSelector.extract_from_selection(sel)
        return if idxs.empty?
        begin
          m.start_operation('Find relatives', true)
          found = []
          GG::ABFSelector.traverse_with_world_t(m.entities) do |e, _t|
            next if GG::ABFSelector.is_clone?(e) || e.get_attribute(META_DICT, 'is_overlay') == true
            bi = GG::ABFSelector.abf_board_index(e)
            found << e if bi && idxs.include?(bi)
          end
          sel.clear
          sel.add(found) unless found.empty?
          m.commit_operation
        rescue => ex
          m.abort_operation
          GG::ABFSelector.dbg("HUD Find relatives error: #{ex}") if GG::ABFSelector.respond_to?(:dbg)
        ensure
          m.select_tool(nil) if GG::ABFSelector.deactivate_after_find?
        end
      end

      # ====== Selection utils (giữ nguyên) ======
      def rect_mode?(p0, x, y) (x - p0.x).abs + (y - p0.y).abs > 6 end
      def normalize_rect(p0x, p0y, p1x, p1y)
        [ [p0x,p1x].min.to_i, [p0y,p1y].min.to_i, [p0x,p1x].max.to_i, [p0y,p1y].max.to_i ]
      end
      def screen_rect_for_entity(ent, view)
        bb = ent.bounds
        sx=[]; sy=[]
        [
          bb.min, Geom::Point3d.new(bb.max.x, bb.min.y, bb.min.z),
          Geom::Point3d.new(bb.max.x, bb.max.y, bb.min.z),
          Geom::Point3d.new(bb.min.x, bb.max.y, bb.min.z),
          Geom::Point3d.new(bb.min.x, bb.min.y, bb.max.z),
          Geom::Point3d.new(bb.max.x, bb.min.y, bb.max.z),
          bb.max,
          Geom::Point3d.new(bb.min.x, bb.max.y, bb.max.z)
        ].each do |pt|
          sp = view.screen_coords(pt); next unless sp
          sx << sp.x; sy << sp.y
        end
        return nil if sx.empty? || sy.empty?
        [sx.min.to_i, sy.min.to_i, sx.max.to_i, sy.max.to_i]
      end
      def rects_intersect?(a, b)
        ax0,ay0,ax1,ay1 = a; bx0,by0,bx1,by1 = b
        !(ax1 < bx0 || bx1 < ax0 || ay1 < by0 || by1 < ay0)
      end
      def current_clones
        return @session_clones unless @session_clones.empty?
        Sketchup.active_model.entities.each do |e|
          next unless e.is_a?(Sketchup::ComponentInstance) || e.is_a?(Sketchup::Group)
          @session_clones << e if is_clone?(e) rescue nil
        end
        @session_clones
      end
      def rect_pick_clones(view, x0, y0, x1, y1)
        norm = normalize_rect(x0, y0, x1, y1)
        hits = []
        current_clones.each do |ent|
          r = screen_rect_for_entity(ent, view)
          hits << ent if r && rects_intersect?(norm, r)
        end
        hits
      end
      def clone_in_path(path)
        return nil unless path && !path.empty?
        path.reverse_each do |e|
          if (e.is_a?(Sketchup::ComponentInstance) || e.is_a?(Sketchup::Group)) && is_clone?(e)
            return e
          end
        end
        nil
      end
      def first_clone_container(ph)
        n = [ph.count.to_i, MAX_PICK].min
        (0...n).each do |i|
          cont = clone_in_path(ph.path_at(i))
          return cont if cont
        end
        nil
      rescue
        nil
      end
      def picked_clone_containers(ph)
        hits = []
        n = [ph.count.to_i, MAX_PICK].min
        (0...n).each do |i|
          cont = clone_in_path(ph.path_at(i))
          hits << cont if cont
        end
        hits.uniq
      rescue
        hits.uniq
      end
      def apply_selection(sel, targets, flags)
        return if targets.nil?
        ctrl  = ((flags & COPY_MODIFIER_MASK) != 0) rescue false
        shift = ((flags & CONSTRAIN_MODIFIER_MASK) != 0) rescue false
        Sketchup.active_model.start_operation('ABF Clone Select', true)
        if ctrl
          targets.each { |e| sel.contains?(e) ? sel.remove(e) : sel.add(e) }
        elsif shift
          sel.add(targets)
        else
          sel.clear; sel.add(targets)
        end
        Sketchup.active_model.commit_operation
      rescue
        Sketchup.active_model.abort_operation
      end

      # ====== Cleanup ======
      def cleanup_clones_list
        model = Sketchup.active_model
        return if @created_clones.empty?
        doomed = []
        model.entities.each{|e| doomed << e if e.respond_to?(:persistent_id) && @created_clones.include?(e.persistent_id)}
        model.start_operation('GG ABF Selector: cleanup clones (list)', true)
        doomed.each{ |e| e.erase! if e.valid? }; model.commit_operation
      rescue; model.abort_operation; end
      def cleanup_clones_attribute
        model = Sketchup.active_model; doomed=[]
        model.entities.each{|e| doomed << e if is_clone?(e) rescue nil}
        return if doomed.empty?
        model.start_operation('GG ABF Selector: cleanup clones (attr)', true)
        doomed.each{|e| e.erase! if e.valid?}; model.commit_operation
      rescue; model.abort_operation; end
      def cleanup_overlays_list
        model = Sketchup.active_model
        return if @created_overlays.empty?
        doomed=[]
        model.entities.each{|e| doomed << e if e.respond_to?(:persistent_id) && @created_overlays.include?(e.persistent_id)}
        model.start_operation('GG ABF Selector: cleanup overlays (list)', true)
        doomed.each{|e| e.erase! if e.valid?}; model.commit_operation
      rescue; model.abort_operation; end
      def cleanup_overlays_attribute
        model = Sketchup.active_model; doomed=[]
        model.entities.each{|e| doomed << e if e.get_attribute(META_DICT, 'is_overlay') == true rescue nil}
        return if doomed.empty?
        model.start_operation('GG ABF Selector: cleanup overlays (attr)', true)
        doomed.each{|e| e.erase! if e.valid?}; model.commit_operation
      rescue; model.abort_operation; end

      # ====== Utility ======
      def hit?(rect, x, y)
        return false unless rect
        x0,y0,x1,y1 = rect
        x>=x0 && x<=x1 && y>=y0 && y<=y1
      end
    end
  end
end
