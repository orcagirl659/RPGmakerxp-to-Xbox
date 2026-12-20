unless defined?(Win32API) && Win32API.respond_to?(:mkxpz_emulated?)
  class Win32API
    def self.mkxpz_emulated? = true
    @mkxpz_warned = {}
    class << self
      attr_reader :mkxpz_warned
    end
    def self.mkxpz_put(buf, bytes, off = 0)
      return 0 unless buf.is_a?(String) && !buf.frozen?
      enc = buf.encoding
      buf.force_encoding(Encoding::BINARY)
      bytes = bytes.b
      room = buf.bytesize - off
      bytes = bytes[0, room] if bytes.bytesize > room
      buf[off, bytes.bytesize] = bytes if room > 0
      buf.force_encoding(enc)
      bytes.bytesize
    end
    def self.mkxpz_str(v) = v.is_a?(String) ? v.b.sub(/\0.*\z/m, '') : nil
    def self.mkxpz_ini_path(f)
      f = mkxpz_str(f).to_s.tr('\\', '/')
      f = f.sub(%r{\A[A-Za-z]:/.*/}, '').sub(%r{\A(\./)+}, '')
      File.exist?(f) ? f : File.basename(f)
    end
    def self.mkxpz_ini_read(f)
      sections = {}
      cur = nil
      (File.binread(mkxpz_ini_path(f)) rescue '').sub(/\A\xEF\xBB\xBF/n, '').each_line do |line|
        line = line.strip
        next if line.empty? || line.start_with?(';')
        if line =~ /\A\[(.*)\]\z/
          cur = (sections[$1.strip.downcase] ||= [$1.strip, {}])
        elsif cur && (i = line.index('='))
          v = line[i + 1..].strip
          v = v[1..-2] if v.size >= 2 && ((v.start_with?('"') && v.end_with?('"')) || (v.start_with?("'") && v.end_with?("'")))
          cur[1][line[0, i].strip.downcase] = [line[0, i].strip, v]
        end
      end
      sections
    end
    def self.mkxpz_ini_write(f, app, key, val)
      path = mkxpz_ini_path(f)
      lines = (File.binread(path) rescue '').split(/\r?\n/)
      app_d = app.downcase
      start = lines.index { |l| l.strip =~ /\A\[(.*)\]\z/ && $1.strip.downcase == app_d }
      if start.nil?
        return 1 if key.nil? || val.nil?
        lines << "[#{app}]" << "#{key}=#{val}"
      else
        stop = (start + 1...lines.size).find { |i| lines[i].strip.start_with?('[') } || lines.size
        if key.nil?
          lines.slice!(start...stop)
        else
          k = (start + 1...stop).find { |i| (j = lines[i].index('=')) && lines[i][0, j].strip.downcase == key.downcase }
          if val.nil?
            lines.delete_at(k) if k
          elsif k
            lines[k] = "#{key}=#{val}"
          else
            lines.insert(stop, "#{key}=#{val}")
          end
        end
      end
      File.binwrite(path, lines.join("\r\n") + "\r\n")
      1
    rescue StandardError
      0
    end
    def self.mkxpz_ticks = (Process.clock_gettime(Process::CLOCK_MONOTONIC) * 1000).to_i & 0xffffffff
    # Virtual keys that the stock RPG Maker keyboard layout maps to game buttons, so a game that polls keys
    # with GetAsyncKeyState still sees the controller.
    MKXPZ_VK_BUTTONS = {
      0x0D => :C, 0x20 => :C, 0x43 => :C, 0x1B => :B, 0x58 => :B, 0x60 => :B, 0x5A => :A, 0x10 => :SHIFT,
      0xA0 => :SHIFT, 0xA1 => :SHIFT, 0x41 => :X, 0x53 => :Y, 0x44 => :Z, 0x51 => :L, 0x21 => :L, 0x57 => :R,
      0x22 => :R, 0x25 => :LEFT, 0x26 => :UP, 0x27 => :RIGHT, 0x28 => :DOWN, 0x11 => :CTRL, 0xA2 => :CTRL,
      0xA3 => :CTRL, 0x12 => :ALT, 0xA4 => :ALT, 0xA5 => :ALT, 0x74 => :F5, 0x75 => :F6, 0x76 => :F7,
      0x77 => :F8, 0x78 => :F9
    }
    MKXPZ_VK_MOUSE = { 0x01 => :MOUSELEFT, 0x02 => :MOUSERIGHT, 0x04 => :MOUSEMIDDLE }
    def self.mkxpz_vk(vk, trigger = false)
      vk = vk.to_i & 0xff
      if (mb = MKXPZ_VK_MOUSE[vk])
        return Input.const_defined?(mb) && (Input.__send__(trigger ? :trigger? : :press?, Input.const_get(mb)) rescue false)
      end
      m = trigger ? :triggerex? : :pressex?
      return true if (Input.__send__(m, vk) rescue false)
      b = MKXPZ_VK_BUTTONS[vk]
      return false unless b && Input.const_defined?(b)
      Input.__send__(trigger ? :trigger? : :press?, Input.const_get(b)) rescue false
    end
    def self.mkxpz_char(vk, shift)
      vk = vk.to_i & 0xff
      case vk
      when 0x41..0x5A then (shift ? vk : vk + 32).chr
      when 0x30..0x39 then shift ? ')!@#$%^&*('[vk - 0x30] : vk.chr
      when 0x60..0x69 then (vk - 0x30).chr
      when 0x20 then ' '
      when 0xBA then shift ? ':' : ';'
      when 0xBB then shift ? '+' : '='
      when 0xBC then shift ? '<' : ','
      when 0xBD then shift ? '_' : '-'
      when 0xBE then shift ? '>' : '.'
      when 0xBF then shift ? '?' : '/'
      when 0xDE then shift ? '"' : "'"
      end
    end
    def self.mkxpz_screen_w = (Graphics.width rescue 640)
    def self.mkxpz_screen_h = (Graphics.height rescue 480)
    MKXPZ_FUNCS = {
      # kernel32
      'getprivateprofilestring' => lambda do |app, key, dflt, buf, size, file|
        size = size.to_i
        app = mkxpz_str(app)
        key = mkxpz_str(key)
        ini = mkxpz_ini_read(file)
        val = if app.nil?
          ini.values.map { |s| s[0] + "\0" }.join
        elsif key.nil?
          (s = ini[app.downcase]) ? s[1].values.map { |k| k[0] + "\0" }.join : ''
        else
          (s = ini[app.downcase]) && (k = s[1][key.downcase]) ? k[1] : mkxpz_str(dflt).to_s
        end
        return 0 if size <= 0
        val = val.b[0, size - 1]
        mkxpz_put(buf, val + "\0")
        val.bytesize
      end,
      'getprivateprofileint' => lambda do |app, key, dflt, file|
        s = mkxpz_ini_read(file)[mkxpz_str(app).to_s.downcase]
        k = s && s[1][mkxpz_str(key).to_s.downcase]
        k ? k[1].to_i : dflt.to_i
      end,
      'writeprivateprofilestring' => ->(app, key, val, file) { mkxpz_ini_write(file, mkxpz_str(app).to_s, mkxpz_str(key), mkxpz_str(val)) },
      'gettickcount' => -> { mkxpz_ticks },
      'gettickcount64' => -> { (Process.clock_gettime(Process::CLOCK_MONOTONIC) * 1000).to_i },
      'timegettime' => -> { mkxpz_ticks },
      'queryperformancecounter' => ->(buf) { mkxpz_put(buf, [Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) / 100].pack('q')); 1 },
      'queryperformancefrequency' => ->(buf) { mkxpz_put(buf, [10_000_000].pack('q')); 1 },
      'getlocaltime' => ->(buf) { t = Time.now; mkxpz_put(buf, [t.year, t.month, t.wday, t.day, t.hour, t.min, t.sec, t.usec / 1000].pack('s8')); 0 },
      'getsystemtime' => ->(buf) { t = Time.now.utc; mkxpz_put(buf, [t.year, t.month, t.wday, t.day, t.hour, t.min, t.sec, t.usec / 1000].pack('s8')); 0 },
      'getcurrentthreadid' => -> { 1 },
      'getcurrentprocessid' => -> { 1 },
      'getmodulehandle' => ->(*) { 1 },
      'getmodulefilename' => ->(_h, buf, size) { s = 'Game.exe'; mkxpz_put(buf, s + "\0") if size.to_i > s.size; s.size },
      'getlasterror' => -> { 0 },
      'getfileattributes' => ->(path) { f = mkxpz_str(path).to_s.tr('\\', '/'); File.directory?(f) ? 0x10 : (File.exist?(f) ? 0x80 : -1) },
      'setfileattributes' => ->(*) { 1 },
      'setlasterror' => ->(*) { 0 },
      'getuserdefaultlangid' => -> { 0x409 },
      'getsystemdefaultlangid' => -> { 0x409 },
      'getuserdefaultuilanguage' => -> { 0x409 },
      'getsystemdefaultuilanguage' => -> { 0x409 },
      'getuserdefaultlcid' => -> { 0x409 },
      'getsystemdefaultlcid' => -> { 0x409 },
      'getacp' => -> { 65001 },
      'getoemcp' => -> { 65001 },
      'getenvironmentvariable' => ->(*) { 0 },
      'getcomputername' => ->(buf, *) { mkxpz_put(buf, "XBOX\0"); 1 },
      'getusername' => ->(buf, *) { mkxpz_put(buf, "Player\0"); 1 },
      'outputdebugstring' => ->(s) { $stdout.puts(mkxpz_str(s).to_s); 0 },
      'sleep' => ->(ms) { sleep(ms.to_i / 1000.0) if ms.to_i > 0; 0 },
      'multibytetowidechar' => lambda do |_cp, _flags, src, len, buf, buflen|
        s = mkxpz_str(src).to_s
        s = s[0, len.to_i] if len.to_i >= 0
        s = s.dup.force_encoding(Encoding::UTF_8)
        s = s.scrub('?') unless s.valid_encoding?
        w = s.encode(Encoding::UTF_16LE).b
        w += "\0\0".b if len.to_i < 0
        n = w.bytesize / 2
        return n if buflen.to_i == 0
        n = [n, buflen.to_i].min
        mkxpz_put(buf, w[0, n * 2])
        n
      end,
      'widechartomultibyte' => lambda do |_cp, _flags, src, len, buf, buflen, *|
        w = src.is_a?(String) ? src.b : ''.b
        if len.to_i < 0
          i = (0...w.bytesize / 2).find { |j| w.getbyte(j * 2) == 0 && w.getbyte(j * 2 + 1) == 0 }
          w = w[0, (i || w.bytesize / 2) * 2]
        else
          w = w[0, len.to_i * 2]
        end
        s = w.force_encoding(Encoding::UTF_16LE).encode(Encoding::UTF_8, invalid: :replace, undef: :replace).b
        s += "\0".b if len.to_i < 0
        return s.bytesize if buflen.to_i == 0
        mkxpz_put(buf, s[0, buflen.to_i])
        [s.bytesize, buflen.to_i].min
      end,
      # user32: input
      'getasynckeystate' => ->(vk) { mkxpz_vk(vk) ? (mkxpz_vk(vk, true) ? -32767 : -32768) : 0 },
      'getkeystate' => ->(vk) { mkxpz_vk(vk) ? -32768 : 0 },
      'getkeyboardstate' => ->(buf) { mkxpz_put(buf, (0..255).map { |vk| mkxpz_vk(vk) ? 0x80 : 0 }.pack('C*')); 1 },
      'mapvirtualkey' => ->(code, _type = 0) { code.to_i },
      'mapvirtualkeyex' => ->(code, *) { code.to_i },
      'getkeyboardlayout' => ->(*) { 0x04090409 },
      'loadkeyboardlayout' => ->(*) { 0x04090409 },
      'toascii' => lambda do |vk, _scan, state, buf, *|
        st = state.is_a?(String) ? state.b : ''.b
        c = mkxpz_char(vk, (st.getbyte(0x10) || 0) & 0x80 != 0)
        c ? (mkxpz_put(buf, c); 1) : 0
      end,
      'toasciiex' => ->(vk, scan, state, buf, *) { MKXPZ_FUNCS['toascii'].call(vk, scan, state, buf) },
      'tounicode' => lambda do |vk, _scan, state, buf, *|
        st = state.is_a?(String) ? state.b : ''.b
        c = mkxpz_char(vk, (st.getbyte(0x10) || 0) & 0x80 != 0)
        c ? (mkxpz_put(buf, c.encode(Encoding::UTF_16LE).b); 1) : 0
      end,
      'tounicodeex' => ->(vk, scan, state, buf, *) { MKXPZ_FUNCS['tounicode'].call(vk, scan, state, buf) },
      'keybd_event' => ->(*) { 0 },
      'sendinput' => ->(n, *) { n.to_i },
      'getcursorpos' => ->(buf) { mkxpz_put(buf, [(Input.mouse_x rescue 0), (Input.mouse_y rescue 0)].pack('l2')); 1 },
      'screentoclient' => ->(*) { 1 },
      'clienttoscreen' => ->(*) { 1 },
      'setcursorpos' => ->(*) { 1 },
      'showcursor' => ->(show) { show.to_i != 0 ? 1 : 0 },
      'clipcursor' => ->(*) { 1 },
      'setcapture' => ->(*) { 1 },
      'releasecapture' => ->(*) { 1 },
      'getdoubleclicktime' => -> { 500 },
      # user32: window. The game runs inside RetroArch, so window calls succeed and change nothing.
      'findwindow' => ->(*) { 1 },
      'findwindowex' => ->(*) { 1 },
      'getactivewindow' => -> { 1 },
      'getforegroundwindow' => -> { 1 },
      'getfocus' => -> { 1 },
      'getdesktopwindow' => -> { 2 },
      'getparent' => ->(*) { 0 },
      'iswindowvisible' => ->(*) { 1 },
      'iswindow' => ->(*) { 1 },
      'isiconic' => ->(*) { 0 },
      'iszoomed' => ->(*) { 0 },
      'getwindowrect' => ->(_h, buf) { mkxpz_put(buf, [0, 0, mkxpz_screen_w, mkxpz_screen_h].pack('l4')); 1 },
      'getclientrect' => ->(_h, buf) { mkxpz_put(buf, [0, 0, mkxpz_screen_w, mkxpz_screen_h].pack('l4')); 1 },
      'adjustwindowrect' => ->(*) { 1 },
      'adjustwindowrectex' => ->(*) { 1 },
      'getsystemmetrics' => ->(i) { { 0 => mkxpz_screen_w, 1 => mkxpz_screen_h, 16 => mkxpz_screen_w, 17 => mkxpz_screen_h, 78 => mkxpz_screen_w, 79 => mkxpz_screen_h }[i.to_i] || 0 },
      'getwindowlong' => ->(*) { 0 },
      'getwindowlongptr' => ->(*) { 0 },
      'setwindowlong' => ->(*) { 0 },
      'setwindowlongptr' => ->(*) { 0 },
      'getwindowtext' => ->(_h, buf, size) { t = (Win32API.mkxpz_ini_read('Game.ini')['game'][1]['title'][1] rescue 'RGSS Player'); mkxpz_put(buf, t.b[0, [size.to_i - 1, 0].max] + "\0"); t.bytesize },
      'getclassname' => ->(_h, buf, *) { mkxpz_put(buf, "RGSS Player\0"); 11 },
      'getwindowthreadprocessid' => ->(*) { 1 },
      'messagebox' => ->(_h, text, caption, *) { $stdout.puts("[MessageBox] #{mkxpz_str(caption)}: #{mkxpz_str(text)}"); 1 },
      # gdi32
      'getdc' => ->(*) { 1 },
      'getwindowdc' => ->(*) { 1 },
      'releasedc' => ->(*) { 1 },
      'getdevicecaps' => ->(_dc, i) { { 8 => mkxpz_screen_w, 10 => mkxpz_screen_h, 88 => 96, 90 => 96, 12 => 32, 116 => 60 }[i.to_i] || 0 },
      'addfontresource' => ->(*) { 1 },
      'addfontresourceex' => ->(*) { 1 },
      'removefontresource' => ->(*) { 1 },
      'removefontresourceex' => ->(*) { 1 },
      # winmm, shell32
      'timebeginperiod' => ->(*) { 0 },
      'timeendperiod' => ->(*) { 0 },
      'shellexecute' => ->(*) { 42 },
    }
    %w[setwindowpos movewindow showwindow updatewindow setwindowtext setforegroundwindow setactivewindow setfocus
       invalidaterect redrawwindow enablewindow bringwindowtotop flashwindow setwindowrgn sendmessage postmessage
       defwindowproc callwindowproc systemparametersinfo registerhotkey unregisterhotkey seterrormode
       setthreadexecutionstate setprocessdpiaware messagebeep beep closehandle freelibrary].each do |f|
      MKXPZ_FUNCS[f] ||= ->(*) { 1 }
    end
    def self.mkxpz_lookup(func)
      f = func.to_s.downcase
      MKXPZ_FUNCS[f] || (f =~ /[aw]\z/ && MKXPZ_FUNCS[f.chop])
    end
    def initialize(dll, func, import = nil, export = nil, *)
      @dll = dll.to_s
      @func = func.to_s
      @import = import.is_a?(Array) ? import.join : import.to_s
      @export = export.to_s
      @impl = Win32API.mkxpz_lookup(@func)
      unless @impl || Win32API.mkxpz_warned[@func]
        Win32API.mkxpz_warned[@func] = true
        $stdout.puts("[mkxp-z] Win32API #{@dll}:#{@func} is not available in this build; calls return 0")
      end
    end
    def call(*args)
      args = args[0] if args.size == 1 && args[0].is_a?(Array) && @import.size != 1
      return 0 unless @impl
      a = @impl.arity
      req = a < 0 ? -a - 1 : a
      args += [nil] * (req - args.size) if args.size < req
      args = args[0, a] if a >= 0
      r = @impl.call(*args)
      r.is_a?(Integer) ? r : (r ? 1 : 0)
    end
    alias Call call
    # mkxp-z's win32_wrap.rb preload script skips itself when this exists; this emulation replaces it.
    alias mkxp_native_call call
  end
end
