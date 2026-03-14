# encoding: UTF-8
module GG
  module ABFSelector
    module ColorDialog
      module_function

      def open(kind, initial_rgb, &on_save)
        hex = '%02X%02X%02X' % initial_rgb

        html = <<-HTML
          <html>
            <body style="margin:10px;font-family:Segoe UI, sans-serif;">
              <div style="display:flex;align-items:center;gap:10px">
                <input id="c" type="color" value="##{hex}" style="width:140px;height:40px;border:none;">
                <button id="btn" style="height:32px;">Save</button>
              </div>
              <script>
                (function(){
                  var btn = document.getElementById('btn');
                  btn.addEventListener('click', function(){
                    var v = document.getElementById('c').value; // "#RRGGBB"
                    // Gọi callback Ruby qua đối tượng bridge ổn định:
                    if (window.sketchup && window.sketchup.save) {
                      window.sketchup.save(v);
                    } else {
                      // Fallback rất cũ (hầu như không cần dùng):
                      window.location = 'skp:save@' + v;
                    }
                  });
                })();
              </script>
            </body>
          </html>
        HTML

        dlg_title = case kind
          when :overlay then 'Overlay color'
          else 'Color'
        end

        dlg = UI::HtmlDialog.new(
          dialog_title: dlg_title,
          preferences_key: "GG_ABF_COLOR_#{kind}",
          scrollable: false, resizable: false,
          width: 220, height: 110,
          style: UI::HtmlDialog::STYLE_DIALOG
        )
        dlg.set_html(html)

        # Callback Ruby: nhận "#RRGGBB", gọi on_save, rồi đóng dialog bằng timer 0 tick
        dlg.add_action_callback('save') do |dlg_obj, hexstr|
          if hexstr && hexstr =~ /^#[0-9a-fA-F]{6}$/ && on_save
            rgb = [hexstr[1..2].to_i(16), hexstr[3..4].to_i(16), hexstr[5..6].to_i(16)]
            on_save.call(rgb)
          end
          # Đóng dialog an toàn sau khi callback kết thúc vòng sự kiện hiện tại:
          UI.start_timer(0) { dlg.close }
        end

        dlg.show
      end
    end
  end
end
