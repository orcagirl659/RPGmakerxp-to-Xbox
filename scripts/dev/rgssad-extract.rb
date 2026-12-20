# Extract one file from an RGSSAD v1 archive. usage: ruby rgssad-extract.rb archive name out
d = File.binread(ARGV[0]); pos = 8; key = 0xDEADCAFE
nxt = -> { key = (key * 7 + 3) & 0xFFFFFFFF }
u32 = -> { v = d[pos, 4].unpack1("V") ^ key; pos += 4; nxt.(); v }
while pos < d.bytesize
  n = u32.(); name = d[pos, n].bytes.map { |b| b ^ (key & 0xFF).tap { nxt.() } }.pack("C*"); pos += n
  size = u32.(); data = d[pos, size]; pos += size
  if name.tr("\\", "/").casecmp?(ARGV[1])
    k = key; out = data.unpack("V*").map { |w| (w ^ k).tap { k = (k * 7 + 3) & 0xFFFFFFFF } }.pack("V*")
    rest = data.bytesize % 4
    if rest > 0
      tail = data[-rest, rest].bytes.each_with_index.map { |b, i| b ^ ((k >> (8 * i)) & 0xFF) }.pack("C*"); out << tail
    end
    File.binwrite(ARGV[2], out); puts "extracted #{name} (#{size} bytes)"; exit
  end
end
puts "not found"
