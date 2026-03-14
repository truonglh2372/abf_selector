# encoding: UTF-8
module GG
  module ABFSelector
    MENU_CMD_NAME = 'GG ABF Selector'.freeze
    META_DICT     = 'GG_ABF_SELECTOR'.freeze
    PREF_NS       = 'GG_ABF_SELECTOR_PREFS'.freeze

    DEBUG_LOG     = false
    DEBUG_VERBOSE = false
    MAX_PICK      = 4000

    # Overlay alpha mặc định 30% (chỉnh bằng slider)
    DEFAULT_OVERLAY_ALPHA_PCT = 30
    DEFAULT_OVERLAY_RGB  = [255,105,180]  # Hot Pink

    # HUD colors (đã hoán đổi hover ↔ button theo yêu cầu trước)
    HUD_BTN_BG        = [40,140,255]    # màu NÚT
    HUD_BTN_BG_HOVER  = [25,25,25]      # màu HOVER
    HUD_TXT_RGB       = [255,255,255]

    # Marquee / viền (cố định, không cấu hình)
    FIXED_MARQUEE_RGB  = [0,150,255]
    FIXED_SELBOUND_RGB = [255,80,0]

    # Thời hạn bảo vệ (giờ Internet)
    CACHE_TTL_SEC = 30 * 60
    EXPIRY_UTC    = Time.utc(2026, 7, 1, 0, 0, 0)

    # HUD layout
    PAD       = 10
    BTN_H     = 24
    TEXT_SIZE = 10

    # Settings layout (ngang hàng với HUD)
    SW_W = 42
    SW_H = 18
    COL_GAP = 12

    # Slider overlay opacity (0–100%)
    SL_W = 120
    SL_H = 8
    SL_HANDLE_R = 5
		
		# ... trong module GG::ABFSelector
		ICON = 16  # kích thước icon HUD (px)

  end
end
