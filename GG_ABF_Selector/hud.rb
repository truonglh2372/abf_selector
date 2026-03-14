# encoding: UTF-8
module GG
  module ABFSelector
    module HUD
      module_function

      def draw_label(view, x, y, text)
        view.draw_text(Geom::Point3d.new(x, y, 0), text, size: TEXT_SIZE)
      end

      def draw_button(view, rect, hover:, text:)
        x0,y0,x1,y1 = rect
        bg = hover ? HUD_BTN_BG_HOVER : HUD_BTN_BG
        view.drawing_color = Sketchup::Color.new(*bg, 220)
        p1 = Geom::Point3d.new(x0,y0,0); p2 = Geom::Point3d.new(x1,y0,0)
        p3 = Geom::Point3d.new(x1,y1,0); p4 = Geom::Point3d.new(x0,y1,0)
        view.draw2d(GL_QUADS, p1,p2,p3,p4)
        view.drawing_color = Sketchup::Color.new(*HUD_TXT_RGB, 220)
        view.draw2d(GL_LINE_LOOP, p1,p2,p3,p4)
        view.draw_text(Geom::Point3d.new(x0+8, y0+5, 0), text, size: TEXT_SIZE)
      end

      def draw_swatch(view, rect, rgb)
        x0,y0,x1,y1 = rect
        view.drawing_color = Sketchup::Color.new(*rgb, 255)
        p1 = Geom::Point3d.new(x0,y0,0); p2 = Geom::Point3d.new(x1,y0,0)
        p3 = Geom::Point3d.new(x1,y1,0); p4 = Geom::Point3d.new(x0,y1,0)
        view.draw2d(GL_QUADS, p1,p2,p3,p4)
        view.drawing_color = Sketchup::Color.new(255,255,255,220)
        view.draw2d(GL_LINE_LOOP, p1,p2,p3,p4)
      end

      def draw_slider(view, rect, pct)
        x0,y0,x1,y1 = rect
        mid = (y0+y1)/2.0
        view.drawing_color = Sketchup::Color.new(255,255,255,160)
        view.line_width = 2
        view.draw2d(GL_LINES, Geom::Point3d.new(x0,mid,0), Geom::Point3d.new(x1,mid,0))
        t = pct.to_f/100.0
        hx = x0 + t*(x1-x0)
        r = SL_HANDLE_R
        circ = []
        16.times do |i|
          ang = 2*Math::PI*i/16.0
          circ << Geom::Point3d.new(hx + r*Math.cos(ang), mid + r*Math.sin(ang), 0)
        end
        view.drawing_color = Sketchup::Color.new(255,255,255,220)
        view.draw2d(GL_POLYGON, *circ)
      end

      # === NEW: icon buttons 16x16 (no image, vẽ bằng primitive 2D) ===
      # glyph: :board (khung lớn + 4 ô nhỏ), :rel (3 nút + 2 đường nối)
      def draw_icon_button(view, rect, hover:, glyph:)
        x0,y0,x1,y1 = rect
        # nền nút
        bg = hover ? HUD_BTN_BG_HOVER : HUD_BTN_BG
        view.drawing_color = Sketchup::Color.new(*bg, 220)
        p1 = Geom::Point3d.new(x0,y0,0); p2 = Geom::Point3d.new(x1,y0,0)
        p3 = Geom::Point3d.new(x1,y1,0); p4 = Geom::Point3d.new(x0,y1,0)
        view.draw2d(GL_QUADS, p1,p2,p3,p4)
        view.drawing_color = Sketchup::Color.new(255,255,255,220)
        view.draw2d(GL_LINE_LOOP, p1,p2,p3,p4)

        # vẽ glyph trắng
        gx0 = x0 + 3; gy0 = y0 + 3; gx1 = x1 - 3; gy1 = y1 - 3
        case glyph
        when :board
          # khung “board”
          view.draw2d(GL_LINE_LOOP,
            Geom::Point3d.new(gx0,gy0,0), Geom::Point3d.new(gx1,gy0,0),
            Geom::Point3d.new(gx1,gy1,0), Geom::Point3d.new(gx0,gy1,0))
          # 4 ô nhỏ
          w = (gx1-gx0-4)/2.0
          h = (gy1-gy0-4)/2.0
          [[gx0,gy0],[gx0+w+4,gy0],[gx0,gy0+h+4],[gx0+w+4,gy0+h+4]].each do |sx,sy|
            q1 = Geom::Point3d.new(sx+1,   sy+1,   0)
            q2 = Geom::Point3d.new(sx+1+w, sy+1,   0)
            q3 = Geom::Point3d.new(sx+1+w, sy+1+h, 0)
            q4 = Geom::Point3d.new(sx+1,   sy+1+h, 0)
            view.draw2d(GL_LINE_LOOP, q1,q2,q3,q4)
          end
        when :rel
          # 3 nút tròn + 2 đường nối
          cx = (gx0+gx1)/2.0
          top = Geom::Point3d.new(cx, gy0+1, 0)
          left = Geom::Point3d.new(gx0+1, gy1, 0)
          right = Geom::Point3d.new(gx1-1, gy1, 0)
          # nối
          view.draw2d(GL_LINES, top, left, top, right)
          # tròn
          [top,left,right].each do |pt|
            r = 2.5
            circ = []
            12.times do |i|
              ang = 2*Math::PI*i/12.0
              circ << Geom::Point3d.new(pt.x + r*Math.cos(ang), pt.y + r*Math.sin(ang), 0)
            end
            view.draw2d(GL_POLYGON, *circ)
          end
        end
      end
    end
  end
end
