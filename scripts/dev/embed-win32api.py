import sys
rb, sb = sys.argv[1:3]
lines = ['        "' + l.replace('\\','\\\\').replace('"','\\"') + '\\n"' for l in open(rb).read().splitlines()]
c = open(sb).read()
start = c.index('        "unless defined?(Win32API) && Win32API.respond_to?(:mkxpz_emulated?)\\n"')
end = c.index('    );\n    args.push_back("-e ");', start)
c = c[:start] + '\n'.join(lines) + '\n' + c[end:]
open(sb, 'w').write(c)
