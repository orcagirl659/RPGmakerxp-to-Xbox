# Compatibility self-test for the mkxp-z core. Each check logs "[TEST] name: result" to stdout (the RetroArch
# log) and the results are drawn on screen. Built into a playable RMXP project by scripts/test/make-compat-game.sh.
$results = []
def check(name)
  r = begin
    yield
  rescue Exception => e
    "EXC #{e.class}: #{e.message}"
  end
  line = "#{name}: #{r.inspect}"
  $results << line
  $stdout.puts "[TEST] #{line}"
  $stdout.flush rescue nil
end

check("RUBY_VERSION") { RUBY_VERSION }
check("Dir.pwd") { Dir.pwd }
check("File.exist?(Game.ini)") { File.exist?("Game.ini") }

# --- file modes (save files, logs and settings written next to the game) ---
%w[ct_w.txt ct_a.txt ct_ab.txt ct_ap.txt ct_wp.txt ct_rp.txt ct_fw.txt ct_save.rxdata].each { |f| File.delete(f) rescue nil }
check("mode w") { File.open("ct_w.txt", "w") { |f| f.write("abc") }; File.read("ct_w.txt") }
check("mode a twice") { 2.times { |i| File.open("ct_a.txt", "a") { |f| f.write(i.to_s) } }; File.read("ct_a.txt") }
check("mode ab twice") { 2.times { |i| File.open("ct_ab.txt", "ab") { |f| f.write(i.to_s) } }; File.read("ct_ab.txt") }
check("mode a+ new then read") { File.open("ct_ap.txt", "a+") { |f| f.write("1") }; File.open("ct_ap.txt", "a+") { |f| f.write("2"); f.rewind; f.read } }
check("File.write mode a+") { File.write("ct_fw.txt", "x", mode: "a+"); File.write("ct_fw.txt", "y", mode: "a+"); File.read("ct_fw.txt") }
check("mode w+") { File.open("ct_wp.txt", "w+") { |f| f.write("hi"); f.rewind; f.read } }
check("mode r+") { File.write("ct_rp.txt", "hello"); File.open("ct_rp.txt", "r+") { |f| f.write("J"); f.rewind; f.read } }
check("save_data/load_data") { save_data({ "a" => [1, 2] }, "ct_save.rxdata"); load_data("ct_save.rxdata") }
check("Dir.glob ct_*") { Dir.glob("ct_*").sort }
check("mkdir + write") { Dir.mkdir("ct_dir") rescue nil; File.write("ct_dir/x.txt", "z"); File.read("ct_dir/x.txt") }

# --- Win32API calls common in RMXP scripts ---
check("GetPrivateProfileString Title") do
  buf = "\0" * 256
  n = Win32API.new("kernel32", "GetPrivateProfileString", "pppplp", "l").call("Game", "Title", "", buf, 256, ".\\Game.ini")
  buf[0, n]
end
check("GetPrivateProfileStringA missing key") do
  buf = "\0" * 64
  n = Win32API.new("Kernel32.dll", "GetPrivateProfileStringA", %w[p p p p l p], "l").call("Game", "Nope", "dflt", buf, 64, "./Game.ini")
  buf[0, n]
end
check("WritePrivateProfileString") { Win32API.new("kernel32", "WritePrivateProfileString", "pppp", "i").call("Test", "Key", "Val", ".\\ct_test.ini") }
check("GetAsyncKeyState(VK_RETURN)") { Win32API.new("user32", "GetAsyncKeyState", "i", "i").call(0x0D) }
check("GetKeyState(VK_SHIFT)") { Win32API.new("user32", "GetKeyState", "i", "i").call(0x10) }
check("FindWindow") { Win32API.new("user32", "FindWindow", "pp", "l").call("RGSS Player", nil) }
check("GetActiveWindow") { Win32API.new("user32", "GetActiveWindow", "", "l").call }
check("keybd_event (fullscreen toggle)") { k = Win32API.new("user32", "keybd_event", "llll", ""); k.call(0x12, 0, 0, 0); k.call(0x0D, 0, 0, 0); k.call(0x0D, 0, 2, 0); k.call(0x12, 0, 2, 0); :ok }
check("GetSystemMetrics") { g = Win32API.new("user32", "GetSystemMetrics", "i", "i"); [g.call(0), g.call(1)] }
check("GetWindowRect") { r = [0, 0, 0, 0].pack("l4"); Win32API.new("user32", "GetWindowRect", "lp", "i").call(1, r); r.unpack("l4") }
check("GetClientRect") { r = [0, 0, 0, 0].pack("l4"); Win32API.new("user32", "GetClientRect", "lp", "i").call(1, r); r.unpack("l4") }
check("SetWindowPos/MoveWindow") { [Win32API.new("user32", "SetWindowPos", "lliiiii", "i").call(1, 0, 0, 0, 640, 480, 0), Win32API.new("user32", "MoveWindow", "liiiil", "l").call(1, 0, 0, 640, 480, 1)] }
check("ShowCursor") { Win32API.new("user32", "ShowCursor", "i", "i").call(0) }
check("GetCursorPos+ScreenToClient") { pt = [0, 0].pack("ll"); Win32API.new("user32", "GetCursorPos", "p", "i").call(pt); Win32API.new("user32", "ScreenToClient", "lp", "i").call(1, pt); pt.unpack("ll") }
check("GetTickCount") { Win32API.new("kernel32", "GetTickCount", "", "l").call.class }
check("GetUserDefaultLangID") { Win32API.new("kernel32", "GetUserDefaultLangID", "", "i").call }
check("MultiByteToWideChar/WideCharToMultiByte") do
  m2w = Win32API.new("kernel32", "MultiByteToWideChar", "ilpipi", "i")
  w2m = Win32API.new("kernel32", "WideCharToMultiByte", "ilpipipp", "i")
  src = "héllo"
  n = m2w.call(65001, 0, src, -1, nil, 0)
  w = "\0" * (n * 2)
  m2w.call(65001, 0, src, -1, w, n)
  n2 = w2m.call(65001, 0, w, -1, nil, 0, nil, nil)
  out = "\0" * n2
  w2m.call(65001, 0, w, -1, out, n2, nil, nil)
  [n, n2, out.delete("\0").force_encoding("UTF-8")]
end
check("unknown function") { Win32API.new("foo", "Bar", "i", "i").call(1) }

# --- fonts, RTP, audio ---
check("Font.default_name") { Font.default_name }
check("Font.exist? Arial/MS PGothic") { [Font.exist?("Arial"), Font.exist?("MS PGothic")] }
check("RTP windowskin") { b = Bitmap.new("Graphics/Windowskins/001-Blue01"); [b.width, b.height] }
check("RTP BGM (MIDI)") { Audio.bgm_play("Audio/BGM/001-Battle01", 100, 100); :playing }
check("RTP SE (ogg)") { Audio.se_play("Audio/SE/001-System01", 80, 100); :ok }

# --- draw results, then echo button presses ---
sprite = Sprite.new
sprite.bitmap = Bitmap.new(640, 480)
sprite.bitmap.font.size = 14
$results.each_with_index { |l, i| sprite.bitmap.draw_text(4, i * 14, 636, 14, l) }
names = { Input::A => "A", Input::B => "B", Input::C => "C", Input::X => "X", Input::Y => "Y", Input::Z => "Z",
          Input::L => "L", Input::R => "R", Input::SHIFT => "SHIFT", Input::CTRL => "CTRL", Input::ALT => "ALT" }
loop do
  Graphics.update
  Input.update
  names.each { |code, name| $stdout.puts("[INPUT] trigger #{name}") if Input.trigger?(code) }
end
