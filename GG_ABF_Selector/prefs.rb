# encoding: UTF-8
require 'json'
require 'net/http'
require 'time'

module GG
  module ABFSelector
    module Prefs
      module_function

      def read_bool(key, default)
        v = Sketchup.read_default(PREF_NS, key)
        return default if v.nil?
        (v == true) || (v.to_s.downcase == 'true')
      rescue
        default
      end

      def write_bool(key, value)
        Sketchup.write_default(PREF_NS, key, !!value)
      end

      def read_color(key, default_rgb)
        raw = Sketchup.read_default(PREF_NS, key)
        if raw.is_a?(String) && raw =~ /^#?[0-9a-fA-F]{6}$/
          hex = raw.start_with?('#') ? raw[1..-1] : raw
          return [hex[0..1].to_i(16), hex[2..3].to_i(16), hex[4..5].to_i(16)]
        elsif raw.is_a?(String)
          rgb = (JSON.parse(raw) rescue nil)
          return rgb if rgb.is_a?(Array) && rgb.length == 3
        end
        default_rgb
      rescue
        default_rgb
      end

      def write_color(key, rgb)
        Sketchup.write_default(PREF_NS, key, "#%02X%02X%02X" % rgb)
      end

      def read_int(key, default)
        v = Sketchup.read_default(PREF_NS, key)
        v.nil? ? default : v.to_i
      rescue
        default
      end

      def write_int(key, value)
        Sketchup.write_default(PREF_NS, key, value.to_i)
      end
    end
		
		# Auto-find mode: "off" | "rel"
		def auto_find_mode
			v = Sketchup.read_default(PREF_NS, 'auto_find_mode') || 'off'
			v = 'rel' if v == 'on' # backward-compat nếu bản cũ lưu "on"
			%w[off rel].include?(v) ? v : 'off'
		end

		def set_auto_find_mode(v)
			v = v.to_s
			v = 'rel' if v == 'on'
			v = 'off' unless %w[off rel].include?(v)
			Sketchup.write_default(PREF_NS, 'auto_find_mode', v)
		end


    # Overlay color (persist)
    def overlay_rgb; Prefs.read_color('overlay_rgb', DEFAULT_OVERLAY_RGB); end
    def set_overlay_rgb(rgb); Prefs.write_color('overlay_rgb', rgb); end

    # Overlay alpha % (persist)
    def overlay_alpha_pct; Prefs.read_int('overlay_alpha_pct', DEFAULT_OVERLAY_ALPHA_PCT); end
    def set_overlay_alpha_pct(pct); Prefs.write_int('overlay_alpha_pct', [[pct,0].max,100].min); end

    # Convert to material with RGBA
    def overlay_material!
      model = Sketchup.active_model
      mats  = model.materials
      mat   = mats['GG_ABF_Overlay']
      mat ||= mats.add('GG_ABF_Overlay')

      r,g,b = overlay_rgb
      mat.color = Sketchup::Color.new(r,g,b)
      mat.alpha = overlay_alpha_pct.to_f / 100.0  # 0.0..1.0

      mat
    end

    def ensure_transparency_display!
      ro = Sketchup.active_model.rendering_options
      ro['DisplayTransparency'] = true
    rescue
    end

    def deactivate_after_find?
      Prefs.read_bool('deactivate_after_find', true)
    end
    def toggle_deactivate_after_find
      Prefs.write_bool('deactivate_after_find', !deactivate_after_find?)
      begin; UI.beep; rescue; end
    end

    # ---- time guard + dbg giữ nguyên ----
    @_net_time_cache_utc = nil
    @_net_time_cached_at = nil

    def net_time_once(timeout_sec = 2)
      hosts = %w[https://www.google.com https://www.cloudflare.com https://www.microsoft.com]
      hosts.each do |url|
        begin
          uri = URI(url)
          Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: timeout_sec, read_timeout: timeout_sec) do |http|
            resp = http.head('/')
            d = resp['date']
            return Time.httpdate(d).utc if d
          end
        rescue; end
      end
      nil
    end

    def net_time_cached
      if @_net_time_cache_utc && @_net_time_cached_at && (Time.now - @_net_time_cached_at) <= CACHE_TTL_SEC
        return @_net_time_cache_utc
      end
      t = net_time_once
      if t
        @_net_time_cache_utc = t
        @_net_time_cached_at = Time.now
      end
      t
    end

    def allow_run_by_time_guard
      t_net = net_time_cached
      if t_net
        return [false, t_net, 'đã quá 06/2026 (giờ Internet)'] if t_net >= EXPIRY_UTC
        return [true,  t_net, nil]
      end
      t_local = Time.now.utc
      if t_local < EXPIRY_UTC
        [true, t_local, 'không lấy được giờ Internet — dùng tạm giờ máy (chưa quá hạn)']
      else
        [false, nil, 'không lấy được giờ Internet và giờ máy đã quá 06/2026']
      end
    end

    def dbg(msg)
      return unless DEBUG_LOG
      begin; SKETCHUP_CONSOLE.show; rescue; end
      puts "[GG_ABF] #{Time.now.strftime('%H:%M:%S.%3N')} | #{msg}"
    rescue; end
  end
end
