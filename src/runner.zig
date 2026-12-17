const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const crypto = @import("crypto.zig");
const manifest_mod = @import("manifest.zig");

/// The `--opt` level a Roc build uses when nothing names another.
pub const default_opt = "speed";

/// The `roc build --opt` levels that produce an executable to measure.
pub const opt_levels = [_][]const u8{ "speed", "size", "native", "dev" };

pub fn isOptLevel(s: []const u8) bool {
    for (opt_levels) |level| {
        if (std.mem.eql(u8, s, level)) return true;
    }
    return false;
}

/// A Roc compiler under measurement: the binary and the `--opt` level it
/// builds benchmarks with. Two opt levels of one binary are two subjects.
pub const Compiler = struct {
    bin: []const u8,
    opt: []const u8 = default_opt,

    pub fn eql(a: Compiler, b: Compiler) bool {
        return std.mem.eql(u8, a.bin, b.bin) and std.mem.eql(u8, a.opt, b.opt);
    }
};

/// The mean of a set of paired log ratios and how far that mean can be
/// trusted (Welford's online algorithm for numerical stability).
pub const LogRatios = struct {
    n: u64 = 0,
    mean_val: f64 = 0.0,
    m2: f64 = 0.0,

    pub fn add(self: *LogRatios, y: f64) void {
        self.n += 1;
        const nf: f64 = @floatFromInt(self.n);
        const delta = y - self.mean_val;
        self.mean_val += delta / nf;
        const delta2 = y - self.mean_val;
        self.m2 += delta * delta2;
    }

    pub fn mean(self: LogRatios) f64 {
        return if (self.n == 0) 0.0 else self.mean_val;
    }

    /// The standard error of the mean. One pair has no spread to estimate it
    /// from, which reads as zero.
    pub fn stdErr(self: LogRatios) f64 {
        if (self.n < 2) return 0.0;
        const nf: f64 = @floatFromInt(self.n);
        const variance = @max(0.0, self.m2 / (nf - 1.0));
        return @sqrt(variance / nf);
    }

    /// Half the width of the 95% interval of the mean: the standard error
    /// times the Student-t quantile for n-1 degrees of freedom. A job runs a
    /// handful of pairs, and the spread of three says little about the spread
    /// they were drawn from; the quantile is what that ignorance costs (4.3
    /// standard errors for three pairs, where many pairs need 1.96).
    pub fn interval95(self: LogRatios) f64 {
        if (self.n < 2) return 0.0;
        const df = self.n - 1;
        const t = if (df <= t_975.len) t_975[df - 1] else normal_975;
        return t * self.stdErr();
    }

    /// The standard deviation of the normal distribution whose 95% interval
    /// is `interval95`. An estimator that takes each observation's noise as
    /// known and normal is given this, so that it trusts a mean of three
    /// pairs as little as it should.
    pub fn widenedStdErr(self: LogRatios) f64 {
        return self.interval95() / normal_975;
    }
};

pub const normal_975: f64 = 1.959964;

/// The 97.5% quantile of Student's t for 1 to 30 degrees of freedom.
const t_975 = [_]f64{
    12.706, 4.303, 3.182, 2.776, 2.571, 2.447, 2.365, 2.306, 2.262, 2.228,
    2.201,  2.179, 2.160, 2.145, 2.131, 2.120, 2.110, 2.101, 2.093, 2.086,
    2.080,  2.074, 2.069, 2.064, 2.060, 2.056, 2.052, 2.048, 2.045, 2.042,
};

pub const CompileTimings = struct {
    frontend_ms: f64,
    codegen_ms: f64,
    total_ms: f64,
    /// The whole `roc build` process, timed from outside it. The phase times
    /// above are whole milliseconds, which is coarse for a small program.
    wall_ms: f64 = 0.0,
    compile_rss_bytes: u64 = 0,
    compile_insns: u64 = 0,
    compile_cycles: u64 = 0,
};

pub const ExecMeasurement = struct {
    runtime_ns: u64,
    peak_rss_bytes: u64,
    stdout_blake3: [64]u8,
    stdout_text: []u8,
    alloc_count: u64 = 0,
    alloc_bytes: u64 = 0,
    instructions: u64 = 0,
    cycles: u64 = 0,
    branch_misses: u64 = 0,

    pub fn deinit(self: ExecMeasurement, gpa: Allocator) void {
        gpa.free(self.stdout_text);
    }
};

pub const CodeSectionInfo = struct {
    text_bytes: u64,
    total_bytes: u64 = 0,
    code_blake3: [64]u8,
};

pub const PairResult = struct {
    y_fe: f64,
    y_cg: f64,
    y_rt: f64,
    y_rss: f64,
    y_text: f64 = 0.0,
    y_bin_size: f64 = 0.0,
    y_compile_rss: f64 = 0.0,
    y_allocs: f64 = 0.0,
    y_alloc_bytes: f64 = 0.0,
    y_insns: f64 = 0.0,
    y_cycles: f64 = 0.0,
    y_branch_misses: f64 = 0.0,
    same_code: bool = false,
    stdout_blake3: [64]u8,
    /// log(cand / ref) of the build process's wall time and of the
    /// instructions it retired. Instructions vary far less from run to run
    /// than time does; they are zero where the host does not count them.
    y_ct_wall: f64 = 0.0,
    y_ct_insns: f64 = 0.0,
    /// Standard errors of `y_fe`, `y_cg`, `y_ct_wall`, `y_rt` and `y_rss`
    /// over the pairs, widened for how few pairs there were
    /// (`LogRatios.widenedStdErr`); zero when there was one pair or nothing
    /// was run.
    se_fe: f64 = 0.0,
    se_cg: f64 = 0.0,
    se_ct_wall: f64 = 0.0,
    se_rt: f64 = 0.0,
    se_rss: f64 = 0.0,
    base_ct_wall_ms: f64 = 0.0,
    cand_ct_wall_ms: f64 = 0.0,
    base_ct_ms: f64 = 0.0,
    cand_ct_ms: f64 = 0.0,
    base_compile_rss_kb: u64 = 0,
    cand_compile_rss_kb: u64 = 0,
    base_runtime_ms: f64,
    cand_runtime_ms: f64,
    base_rss_kb: u64,
    cand_rss_kb: u64,
    base_text_bytes: u64 = 0,
    cand_text_bytes: u64 = 0,
    base_bin_bytes: u64 = 0,
    cand_bin_bytes: u64 = 0,
    base_allocs: u64 = 0,
    cand_allocs: u64 = 0,
    base_alloc_bytes: u64 = 0,
    cand_alloc_bytes: u64 = 0,
    base_insns: u64 = 0,
    cand_insns: u64 = 0,
    base_cycles: u64 = 0,
    cand_cycles: u64 = 0,
    base_branch_misses: u64 = 0,
    cand_branch_misses: u64 = 0,
    agreed_via_tol: bool = false,
    perturbed_ok: bool = false,
};

/// Inspect a compiled Mach-O 64-bit or ELF 64-bit executable.
/// Returns the exact `.text` / `__text` byte length, total file size, and a BLAKE3
/// digest over ALL loadable code + static data sections (`__TEXT`, `__DATA_CONST`,
/// non-zerofill `__DATA` on Mach-O; `SHF_ALLOC` non-`SHT_NOBITS` non-`SHT_NOTE` on
/// ELF), ignoring linker UUIDs, build-ids, timestamps, and code-signing metadata.
/// Hashing all loadable sections ensures changes in `.rodata` / CTFE tables / jump
/// tables never falsely trigger `same_code = true`.
pub fn inspectCodeSectionBytes(bytes: []const u8) !CodeSectionInfo {
    const Blake3 = std.crypto.hash.Blake3;

    // 1. Mach-O 64-bit (macOS arm64 / x86_64)
    if (bytes.len >= @sizeOf(std.macho.mach_header_64)) {
        const magic = std.mem.readInt(u32, bytes[0..4], .little);
        if (magic == std.macho.MH_MAGIC_64) {
            const hdr = std.mem.bytesToValue(std.macho.mach_header_64, bytes[0..@sizeOf(std.macho.mach_header_64)]);
            var hasher = Blake3.init(.{});
            var text_bytes: u64 = 0;
            var found_text = false;
            var off: usize = @sizeOf(std.macho.mach_header_64);
            var cmd_idx: u32 = 0;
            while (cmd_idx < hdr.ncmds and off + 8 <= bytes.len) : (cmd_idx += 1) {
                const cmd = std.mem.readInt(u32, bytes[off..][0..4], .little);
                const cmdsize = std.mem.readInt(u32, bytes[off + 4 ..][0..4], .little);
                if (cmdsize < 8 or off + cmdsize > bytes.len) break;
                if (cmd == @intFromEnum(std.macho.LC.SEGMENT_64) and cmdsize >= @sizeOf(std.macho.segment_command_64)) {
                    const seg = std.mem.bytesToValue(
                        std.macho.segment_command_64,
                        bytes[off..][0..@sizeOf(std.macho.segment_command_64)],
                    );
                    const segname = std.mem.sliceTo(&seg.segname, 0);
                    const is_loadable = std.mem.eql(u8, segname, "__TEXT") or
                        std.mem.eql(u8, segname, "__DATA_CONST") or
                        std.mem.eql(u8, segname, "__DATA");
                    if (is_loadable) {
                        var sect_off = off + @sizeOf(std.macho.segment_command_64);
                        var si: u32 = 0;
                        while (si < seg.nsects and sect_off + @sizeOf(std.macho.section_64) <= off + cmdsize) : (si += 1) {
                            const sect = std.mem.bytesToValue(
                                std.macho.section_64,
                                bytes[sect_off..][0..@sizeOf(std.macho.section_64)],
                            );
                            const sectname = std.mem.sliceTo(&sect.sectname, 0);
                            const sect_type = sect.flags & std.macho.SECTION_TYPE;
                            const is_zerofill = (sect_type == std.macho.S_ZEROFILL or
                                sect_type == std.macho.S_GB_ZEROFILL or
                                sect_type == std.macho.S_THREAD_LOCAL_ZEROFILL);
                            if (std.mem.eql(u8, segname, "__TEXT") and std.mem.eql(u8, sectname, "__text")) {
                                text_bytes = sect.size;
                                found_text = true;
                            }
                            hasher.update(segname);
                            hasher.update("\x00");
                            hasher.update(sectname);
                            hasher.update("\x00");
                            var sz_buf: [8]u8 = undefined;
                            std.mem.writeInt(u64, &sz_buf, sect.size, .little);
                            hasher.update(&sz_buf);
                            if (!is_zerofill and sect.size > 0) {
                                const start: usize = @intCast(sect.offset);
                                const len: usize = @intCast(sect.size);
                                if (start + len <= bytes.len) {
                                    hasher.update(bytes[start .. start + len]);
                                }
                            }
                            sect_off += @sizeOf(std.macho.section_64);
                        }
                    }
                }
                off += cmdsize;
            }
            if (!found_text) return error.TextSectionNotFound;
            var digest: [32]u8 = undefined;
            hasher.final(&digest);
            return .{
                .text_bytes = text_bytes,
                .total_bytes = bytes.len,
                .code_blake3 = std.fmt.bytesToHex(digest, .lower),
            };
        }
    }

    // 2. ELF 64-bit (Linux x86_64 / arm64)
    if (bytes.len >= @sizeOf(std.elf.Elf64_Ehdr) and std.mem.eql(u8, bytes[0..4], "\x7fELF") and bytes[4] == std.elf.ELFCLASS64) {
        const ehdr = std.mem.bytesToValue(std.elf.Elf64_Ehdr, bytes[0..@sizeOf(std.elf.Elf64_Ehdr)]);
        const sh_size: usize = ehdr.e_shentsize;
        if (sh_size < @sizeOf(std.elf.Elf64_Shdr) or ehdr.e_shoff == 0) return error.TextSectionNotFound;
        const strtab_hdr_off: usize = @intCast(ehdr.e_shoff + @as(u64, ehdr.e_shstrndx) * sh_size);
        if (strtab_hdr_off + @sizeOf(std.elf.Elf64_Shdr) > bytes.len) return error.TextSectionNotFound;
        const strtab_hdr = std.mem.bytesToValue(std.elf.Elf64_Shdr, bytes[strtab_hdr_off..][0..@sizeOf(std.elf.Elf64_Shdr)]);
        const strtab_start: usize = @intCast(strtab_hdr.sh_offset);
        const strtab_end: usize = strtab_start + @as(usize, @intCast(strtab_hdr.sh_size));
        if (strtab_end > bytes.len) return error.TextSectionNotFound;
        const strtab = bytes[strtab_start..strtab_end];

        var hasher = Blake3.init(.{});
        var text_bytes: u64 = 0;
        var found_text = false;
        var si: u16 = 0;
        while (si < ehdr.e_shnum) : (si += 1) {
            const hoff: usize = @intCast(ehdr.e_shoff + @as(u64, si) * sh_size);
            if (hoff + @sizeOf(std.elf.Elf64_Shdr) > bytes.len) break;
            const sh = std.mem.bytesToValue(std.elf.Elf64_Shdr, bytes[hoff..][0..@sizeOf(std.elf.Elf64_Shdr)]);
            const name_off: usize = @intCast(sh.sh_name);
            const name: []const u8 = if (name_off < strtab.len) std.mem.sliceTo(strtab[name_off..], 0) else "";
            if (std.mem.eql(u8, name, ".text")) {
                text_bytes = sh.sh_size;
                found_text = true;
            }
            // Hash all allocated sections except SHT_NOTE (build-id) and SHT_NOBITS (.bss size still framed)
            if ((sh.sh_flags & std.elf.SHF_ALLOC) != 0 and sh.sh_type != std.elf.SHT_NOTE) {
                hasher.update(name);
                hasher.update("\x00");
                var sz_buf: [8]u8 = undefined;
                std.mem.writeInt(u64, &sz_buf, sh.sh_size, .little);
                hasher.update(&sz_buf);
                if (sh.sh_type != std.elf.SHT_NOBITS and sh.sh_size > 0) {
                    const start: usize = @intCast(sh.sh_offset);
                    const len: usize = @intCast(sh.sh_size);
                    if (start + len <= bytes.len) {
                        hasher.update(bytes[start .. start + len]);
                    }
                }
            }
        }
        if (!found_text) return error.TextSectionNotFound;
        var digest: [32]u8 = undefined;
        hasher.final(&digest);
        return .{
            .text_bytes = text_bytes,
            .total_bytes = bytes.len,
            .code_blake3 = std.fmt.bytesToHex(digest, .lower),
        };
    }

    return error.UnsupportedBinaryFormat;
}

pub fn inspectCodeSection(gpa: Allocator, io: Io, bin_path: []const u8) !CodeSectionInfo {
    const bytes = try Io.Dir.cwd().readFileAlloc(io, bin_path, gpa, .limited(256 * 1024 * 1024));
    defer gpa.free(bytes);
    return inspectCodeSectionBytes(bytes);
}

pub fn detectArchId() u64 {
    return switch (builtin.os.tag) {
        .macos => if (builtin.cpu.arch == .aarch64) 0 else 3,
        .linux => if (builtin.cpu.arch == .aarch64) 2 else 1,
        else => if (builtin.cpu.arch == .aarch64) 0 else 1,
    };
}

pub fn detectRocTargetName() []const u8 {
    return switch (builtin.os.tag) {
        .macos => if (builtin.cpu.arch == .aarch64) "arm64mac" else "x64mac",
        .linux => if (builtin.cpu.arch == .aarch64) "arm64glibc" else "x64glibc",
        else => if (builtin.cpu.arch == .aarch64) "arm64glibc" else "x64glibc",
    };
}

/// `roc build --target=...` for this machine. A compiler's default target need not be the
/// one whose inputs the benchmark platforms prepare (on Linux it is static musl, and they
/// prepare this machine's glibc), so every build names it.
pub const roc_target_flag = "--target=" ++ detectRocTargetName();

/// What a Linux link needs besides the host: the C runtime's startup objects and the C
/// library, under the names the platforms' glibc targets list them by. They are this
/// machine's own, so a benchmark links the libc its C baseline links.
const linux_runtime_inputs = [_]struct { name: []const u8, system_name: []const u8 }{
    .{ .name = "Scrt1.o", .system_name = "Scrt1.o" },
    .{ .name = "crti.o", .system_name = "crti.o" },
    .{ .name = "crtn.o", .system_name = "crtn.o" },
    // The shared object itself: a system's `libc.so` is a linker script.
    .{ .name = "libc.so", .system_name = "libc.so.6" },
};

/// Copy this machine's C runtime inputs into a platform's target directory, asking the C
/// compiler where each one is.
fn stageLinuxRuntimeInputs(gpa: Allocator, io: Io, target_dir: []const u8) !void {
    for (linux_runtime_inputs) |input| {
        const dest = try std.fs.path.join(gpa, &.{ target_dir, input.name });
        defer gpa.free(dest);
        if (Io.Dir.cwd().access(io, dest, .{})) |_| continue else |_| {}

        const query = try std.fmt.allocPrint(gpa, "-print-file-name={s}", .{input.system_name});
        defer gpa.free(query);
        const found = try std.process.run(gpa, io, .{ .argv = &.{ "clang", query } });
        defer gpa.free(found.stdout);
        defer gpa.free(found.stderr);
        // A file the compiler cannot find is echoed back as the bare name.
        const src = std.mem.trim(u8, found.stdout, " \r\n");
        if (!std.fs.path.isAbsolute(src)) {
            std.debug.print("cannot find this machine's {s}; install the C library's development files (libc6-dev or glibc-devel)\n", .{input.system_name});
            return error.LinuxRuntimeInputNotFound;
        }
        const cp = try std.process.run(gpa, io, .{ .argv = &.{ "cp", src, dest } });
        defer gpa.free(cp.stdout);
        defer gpa.free(cp.stderr);
        switch (cp.term) {
            .exited => |code| if (code != 0) return error.LinuxRuntimeInputNotFound,
            else => return error.LinuxRuntimeInputNotFound,
        }
    }
}

/// Whether `perf stat` can count for this user. It is installed on machines where it is
/// not permitted (`perf_event_paranoid`) or has no counters (most VMs), and there it
/// exits without running the program it was given.
var linux_perf_usable: ?bool = null;

fn linuxPerfUsable(gpa: Allocator, io: Io) bool {
    if (linux_perf_usable) |known| return known;
    const usable = blk: {
        const res = std.process.run(gpa, io, .{
            .argv = &.{ "/usr/bin/perf", "stat", "-x", "|", "-e", "instructions,cycles,branch-misses", "--", "/bin/true" },
        }) catch break :blk false;
        defer gpa.free(res.stdout);
        defer gpa.free(res.stderr);
        break :blk switch (res.term) {
            .exited => |code| code == 0 and
                std.mem.indexOf(u8, res.stderr, "<not supported>") == null and
                std.mem.indexOf(u8, res.stderr, "<not counted>") == null,
            else => false,
        };
    };
    linux_perf_usable = usable;
    return usable;
}

/// Optional host environment values seeded by `main()` so compiler invocations get
/// a clean environment (with `HOME` and `PATH` intact, while stripping `ROC_PASS_STATS`,
/// `ROC_DISABLE_PASS`, `Malloc*`, `DYLD_*`, `LD_*`, `GLIBC_TUNABLES`).
pub var host_home: ?[]const u8 = null;
pub var host_path: ?[]const u8 = null;
/// Explicit opt-out for macOS `sandbox-exec` when running inside an outer Seatbelt sandbox.
pub var disable_sandbox: bool = false;

/// Build the minimal scrubbed environment for all timed/verified benchmark children.
/// Strips `MallocNanoZone`, `Malloc*`, `DYLD_*`, `LD_*`, `GLIBC_TUNABLES` so allocator
/// environment switches cannot skew Roc vs C measurements.
pub fn buildTimedEnv(gpa: Allocator) !std.process.Environ.Map {
    var env = std.process.Environ.Map.init(gpa);
    errdefer env.deinit();
    try env.put("LC_ALL", "C");
    try env.put("PATH", "/usr/bin:/bin");
    return env;
}

/// Build a scrubbed environment for `roc build` / `roc check` / `roc test` invocations.
pub fn buildCleanCompilerEnv(gpa: Allocator) !std.process.Environ.Map {
    var env = std.process.Environ.Map.init(gpa);
    errdefer env.deinit();
    try env.put("LC_ALL", "C");
    try env.put("HOME", host_home orelse "/tmp");
    try env.put("PATH", host_path orelse "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin");
    return env;
}

/// Ensure shared minimal C host archives (`benchmarks/platform` and `benchmarks/platform_alloc`)
/// are compiled for the current host target (`targets/<target>/libhost.a`).
pub fn ensurePlatformHosts(gpa: Allocator, io: Io) !void {
    const target_name = detectRocTargetName();
    const plat_dirs = [_][]const u8{ "benchmarks/platform", "benchmarks/platform_alloc", "benchmarks/platform_hosted" };

    for (plat_dirs) |pdir| {
        const host_c = try std.fs.path.join(gpa, &.{ pdir, "host.c" });
        defer gpa.free(host_c);
        // Skip if this platform directory does not exist in current working tree
        Io.Dir.cwd().access(io, host_c, .{}) catch continue;

        const target_dir = try std.fs.path.join(gpa, &.{ pdir, "targets", target_name });
        defer gpa.free(target_dir);
        const lib_path = try std.fs.path.join(gpa, &.{ target_dir, "libhost.a" });
        defer gpa.free(lib_path);

        const need_rebuild = blk: {
            const lib_stat = Io.Dir.cwd().statFile(io, lib_path, .{}) catch break :blk true;
            const src_stat = Io.Dir.cwd().statFile(io, host_c, .{}) catch break :blk false;
            break :blk src_stat.mtime.nanoseconds > lib_stat.mtime.nanoseconds;
        };
        try Io.Dir.cwd().createDirPath(io, target_dir);
        if (builtin.os.tag == .linux) try stageLinuxRuntimeInputs(gpa, io, target_dir);
        if (!need_rebuild) continue;

        const obj_path = try std.fs.path.join(gpa, &.{ target_dir, "host.o" });
        defer gpa.free(obj_path);

        const cc_res = try std.process.run(gpa, io, .{
            .argv = &.{ "clang", "-O3", "-std=c11", "-Wall", "-Wextra", "-c", host_c, "-o", obj_path },
        });
        defer gpa.free(cc_res.stdout);
        defer gpa.free(cc_res.stderr);
        switch (cc_res.term) {
            .exited => |code| if (code != 0) {
                std.debug.print("failed to compile {s}: {s}\n", .{ host_c, cc_res.stderr });
                return error.HostBuildFailed;
            },
            else => return error.HostBuildFailed,
        }

        const ar_res = try std.process.run(gpa, io, .{
            .argv = &.{ "ar", "rcs", lib_path, obj_path },
        });
        defer gpa.free(ar_res.stdout);
        defer gpa.free(ar_res.stderr);
        Io.Dir.cwd().deleteFile(io, obj_path) catch {};
        switch (ar_res.term) {
            .exited => |code| if (code != 0) {
                std.debug.print("failed to archive {s}: {s}\n", .{ lib_path, ar_res.stderr });
                return error.HostBuildFailed;
            },
            else => return error.HostBuildFailed,
        }
    }
}

/// If a benchmark declares `source_git` + `source_rev`, materialize that upstream repo
/// at `<repo_dir>/.upstream` pinned to `source_rev` and apply `source_patch` if present.
pub fn prepareExternalSource(gpa: Allocator, io: Io, repo_dir: []const u8, m: manifest_mod.Manifest) !void {
    if (m.source_git.len == 0) return;
    const up_dir = try std.fs.path.join(gpa, &.{ repo_dir, ".upstream" });
    defer gpa.free(up_dir);
    const pin_file = try std.fs.path.join(gpa, &.{ up_dir, ".rev_pinned" });
    defer gpa.free(pin_file);

    var patch_bytes_opt: ?[]u8 = null;
    defer if (patch_bytes_opt) |pb| gpa.free(pb);
    var patch_hash_buf: [64]u8 = @splat('0');
    const patch_hash: []const u8 = if (m.source_patch.len > 0) blk: {
        const patch_path = try std.fs.path.join(gpa, &.{ repo_dir, m.source_patch });
        defer gpa.free(patch_path);
        const pb = try Io.Dir.cwd().readFileAlloc(io, patch_path, gpa, .limited(2 * 1024 * 1024));
        patch_bytes_opt = pb;
        patch_hash_buf = crypto.blake3Hex(pb);
        break :blk &patch_hash_buf;
    } else "-";

    const expected_pin = try std.fmt.allocPrint(gpa, "{s}|{s}|{s}", .{ m.source_git, m.source_rev, patch_hash });
    defer gpa.free(expected_pin);

    if (Io.Dir.cwd().readFileAlloc(io, pin_file, gpa, .limited(1024))) |existing| {
        defer gpa.free(existing);
        if (std.mem.eql(u8, std.mem.trim(u8, existing, " \r\n"), expected_pin)) {
            return; // Already materialized at pinned source, revision, and patch
        }
    } else |_| {}

    const git_timeout: Io.Timeout = .{ .duration = .{ .raw = Io.Duration.fromSeconds(120), .clock = .awake } };

    // Reuse an existing local `.upstream` checkout when its origin matches and `source_rev`
    // is already present locally (avoids unnecessary network clones on patch/pin updates).
    var reused_local = false;
    if (m.source_rev.len > 0) {
        const url_res = std.process.run(gpa, io, .{
            .argv = &.{ "git", "-C", up_dir, "remote", "get-url", "origin" },
            .timeout = git_timeout,
        }) catch null;
        if (url_res) |ur| {
            defer gpa.free(ur.stdout);
            defer gpa.free(ur.stderr);
            const url_ok = switch (ur.term) {
                .exited => |c| c == 0 and std.mem.eql(u8, std.mem.trim(u8, ur.stdout, " \r\n"), m.source_git),
                else => false,
            };
            if (url_ok) {
                const reset_res = std.process.run(gpa, io, .{
                    .argv = &.{ "git", "-C", up_dir, "checkout", "--force", "--detach", m.source_rev },
                    .timeout = git_timeout,
                }) catch null;
                if (reset_res) |rr| {
                    defer gpa.free(rr.stdout);
                    defer gpa.free(rr.stderr);
                    const rr_ok = switch (rr.term) {
                        .exited => |c| c == 0,
                        else => false,
                    };
                    if (rr_ok) {
                        const clean_res = std.process.run(gpa, io, .{
                            .argv = &.{ "git", "-C", up_dir, "clean", "-fd" },
                            .timeout = git_timeout,
                        }) catch null;
                        if (clean_res) |cr| {
                            defer gpa.free(cr.stdout);
                            defer gpa.free(cr.stderr);
                            reused_local = switch (cr.term) {
                                .exited => |c| c == 0,
                                else => false,
                            };
                        }
                    }
                }
            }
        }
    }

    if (!reused_local) {
        // Clean stale .upstream if any, then clone
        Io.Dir.cwd().deleteTree(io, up_dir) catch {};
        const clone_res = try std.process.run(gpa, io, .{
            .argv = &.{ "git", "clone", "--depth", "1", m.source_git, up_dir },
            .timeout = git_timeout,
        });
        defer gpa.free(clone_res.stdout);
        defer gpa.free(clone_res.stderr);
        switch (clone_res.term) {
            .exited => |code| if (code != 0) {
                std.debug.print("git clone {s} failed:\n{s}\n", .{ m.source_git, clone_res.stderr });
                return error.ExternalSourceFetchFailed;
            },
            else => return error.ExternalSourceFetchFailed,
        }

        if (m.source_rev.len > 0) {
            // Ensure exact pinned commit (fetch if shallow clone missed it)
            const co_res = try std.process.run(gpa, io, .{
                .argv = &.{ "git", "-C", up_dir, "checkout", "--detach", m.source_rev },
                .timeout = git_timeout,
            });
            defer gpa.free(co_res.stdout);
            defer gpa.free(co_res.stderr);
            const co_ok = switch (co_res.term) {
                .exited => |c| c == 0,
                else => false,
            };
            if (!co_ok) {
                const fetch_res = try std.process.run(gpa, io, .{
                    .argv = &.{ "git", "-C", up_dir, "fetch", "--depth", "1", "origin", m.source_rev },
                    .timeout = git_timeout,
                });
                defer gpa.free(fetch_res.stdout);
                defer gpa.free(fetch_res.stderr);
                const co2 = try std.process.run(gpa, io, .{
                    .argv = &.{ "git", "-C", up_dir, "checkout", "--detach", m.source_rev },
                    .timeout = git_timeout,
                });
                defer gpa.free(co2.stdout);
                defer gpa.free(co2.stderr);
                switch (co2.term) {
                    .exited => |c| if (c != 0) return error.ExternalSourceFetchFailed,
                    else => return error.ExternalSourceFetchFailed,
                }
            }
        }
    }

    if (patch_bytes_opt) |patch_bytes| {
        const tmp_patch = try std.fs.path.join(gpa, &.{ up_dir, ".roc_bench_patch.diff" });
        defer gpa.free(tmp_patch);
        try Io.Dir.cwd().writeFile(io, .{ .sub_path = tmp_patch, .data = patch_bytes });
        defer Io.Dir.cwd().deleteFile(io, tmp_patch) catch {};

        const apply_res = try std.process.run(gpa, io, .{
            .argv = &.{ "git", "-C", up_dir, "apply", ".roc_bench_patch.diff" },
            .timeout = git_timeout,
        });
        defer gpa.free(apply_res.stdout);
        defer gpa.free(apply_res.stderr);
        switch (apply_res.term) {
            .exited => |c| if (c != 0) {
                std.debug.print("git apply {s} failed:\n{s}\n", .{ m.source_patch, apply_res.stderr });
                return error.ExternalSourcePatchFailed;
            },
            else => return error.ExternalSourcePatchFailed,
        }
    }

    try Io.Dir.cwd().writeFile(io, .{ .sub_path = pin_file, .data = expected_pin });
}

pub const OutputMatch = enum { exact, tol, diff };

/// Compare two benchmark outputs: exact match first, then optional declared relative float
/// tolerance on `key=value` lines (matching Beat-C's explicit `float_rel_tol`).
pub fn compareOutputs(a: []const u8, b: []const u8, float_rel_tol: f64) OutputMatch {
    const sa = std.mem.trim(u8, a, " \t\r\n");
    const sb = std.mem.trim(u8, b, " \t\r\n");
    if (std.mem.eql(u8, sa, sb)) return .exact;
    if (float_rel_tol > 0.0) {
        const eq_a = std.mem.indexOfScalar(u8, sa, '=') orelse return .diff;
        const eq_b = std.mem.indexOfScalar(u8, sb, '=') orelse return .diff;
        if (!std.mem.eql(u8, sa[0..eq_a], sb[0..eq_b])) return .diff;
        const fa = std.fmt.parseFloat(f64, sa[eq_a + 1 ..]) catch return .diff;
        const fb = std.fmt.parseFloat(f64, sb[eq_b + 1 ..]) catch return .diff;
        const denom = @max(@max(@abs(fa), @abs(fb)), 1.0);
        const rel = @abs(fa - fb) / denom;
        if (rel < float_rel_tol) return .tol;
    }
    return .diff;
}

/// Classify changed compiler source paths into explicit hardware-boundary scope:
///   - "boundary": touches codegen/backend, inlining/specialization, allocator, or linker
///     (can diverge across CPU microarchitectures/OS allocators even if `.text` size is unchanged)
///   - "monotone": touches only higher-level IR/frontend/stdlib passes
///   - "auto": no recognizable compiler source diff
pub fn classifyChangedCompilerPaths(paths_text: []const u8) []const u8 {
    var saw_any = false;
    var lines = std.mem.splitScalar(u8, paths_text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r\n");
        if (line.len == 0) continue;
        // Strip git status --porcelain prefix if present (" M src/..." or "?? src/...")
        const path = if (line.len > 3 and line[2] == ' ') std.mem.trim(u8, line[3..], " ") else line;
        if (!std.mem.startsWith(u8, path, "src/")) continue;
        saw_any = true;
        if (std.mem.startsWith(u8, path, "src/backend/") or
            std.mem.indexOf(u8, path, "inline") != null or
            std.mem.indexOf(u8, path, "spec_constr") != null or
            std.mem.indexOf(u8, path, "specialize") != null or
            std.mem.indexOf(u8, path, "alloc") != null or
            std.mem.indexOf(u8, path, "linker") != null)
        {
            return "boundary";
        }
    }
    return if (saw_any) "monotone" else "auto";
}

/// Inspect the git worktree containing `compiler_path` (if any) to record explicit
/// compiler-layer scope (`"monotone"` | `"boundary"` | `"auto"`).
pub fn detectCompilerScope(gpa: Allocator, io: Io, compiler_path: []const u8) []const u8 {
    const dir = std.fs.path.dirname(compiler_path) orelse ".";
    const top_res = std.process.run(gpa, io, .{
        .argv = &.{ "git", "--no-optional-locks", "-C", dir, "rev-parse", "--show-toplevel" },
    }) catch return "auto";
    defer gpa.free(top_res.stdout);
    defer gpa.free(top_res.stderr);
    const repo = std.mem.trim(u8, top_res.stdout, " \r\n");
    if (repo.len == 0) return "auto";

    var combined: std.ArrayList(u8) = .empty;
    defer combined.deinit(gpa);

    if (std.process.run(gpa, io, .{
        .argv = &.{ "git", "--no-optional-locks", "-C", repo, "diff", "--name-only", "main...HEAD" },
    })) |diff_res| {
        defer gpa.free(diff_res.stdout);
        defer gpa.free(diff_res.stderr);
        combined.appendSlice(gpa, diff_res.stdout) catch {};
        combined.append(gpa, '\n') catch {};
    } else |_| {}

    if (std.process.run(gpa, io, .{
        .argv = &.{ "git", "--no-optional-locks", "-C", repo, "status", "--porcelain", "--", "src" },
    })) |st_res| {
        defer gpa.free(st_res.stdout);
        defer gpa.free(st_res.stderr);
        combined.appendSlice(gpa, st_res.stdout) catch {};
    } else |_| {}

    return classifyChangedCompilerPaths(combined.items);
}

pub fn checkCompilerBuildMode(gpa: Allocator, io: Io, roc_bin: []const u8, allow_debug: bool) !void {
    const res = try std.process.run(gpa, io, .{
        .argv = &.{ roc_bin, "--version" },
        .timeout = .{ .duration = .{ .raw = Io.Duration.fromSeconds(30), .clock = .awake } },
    });
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);

    switch (res.term) {
        .exited => |code| if (code != 0) return error.CompilerVersionCheckFailed,
        else => return error.CompilerVersionCheckFailed,
    }

    const combined = if (res.stdout.len > 0) res.stdout else res.stderr;
    if (!allow_debug) {
        if (std.mem.indexOf(u8, combined, "debug-") != null or
            std.mem.indexOf(u8, combined, "release-safe-") != null or
            std.mem.indexOf(u8, combined, "release-small-") != null or
            std.mem.indexOf(u8, combined, "release-fast-") == null)
        {
            return error.DebugCompilerRejected;
        }
    }
}

/// Milliseconds from a completed `roc build --timings` row such as
///   `  ✓ Type Checking                                40ms, RSS 12MB - 46MB`
///   `  ✓ LLVM Optimize + Emit                      5_655ms, RSS 158MB - 295MB`
/// The compiler groups the digits of a duration in threes with `_`.
pub fn parseMsFromLine(line: []const u8) ?f64 {
    return if (findDuration(line)) |d| d.ms else null;
}

const Duration = struct {
    ms: f64,
    /// Where the number starts in the row.
    start: usize,
};

/// The first `<digits>[.<digits>]ms` in `line`. A row's name may itself contain "ms".
fn findDuration(line: []const u8) ?Duration {
    var from: usize = 0;
    while (std.mem.indexOfPos(u8, line, from, "ms")) |ms_idx| : (from = ms_idx + 2) {
        var start = ms_idx;
        var saw_dot = false;
        var digits: usize = 0;
        while (start > 0) {
            const c = line[start - 1];
            if (std.ascii.isDigit(c)) {
                digits += 1;
            } else if (c == '_' and digits > 0) {
                // Digit group separator
            } else if (c == '.' and !saw_dot and digits > 0) {
                saw_dot = true;
            } else {
                break;
            }
            start -= 1;
        }
        if (digits > 0) {
            var clean: [64]u8 = undefined;
            var n: usize = 0;
            for (line[start..ms_idx]) |c| {
                if (c == '_') continue;
                if (n < clean.len) {
                    clean[n] = c;
                    n += 1;
                }
            }
            if (std.fmt.parseFloat(f64, clean[0..n])) |val| {
                return .{ .ms = val, .start = start };
            } else |_| {}
        }
    }
    return null;
}

const phase_row_prefix = "  ✓ ";

/// The phases that run before any code is generated for the program.
const frontend_phases = [_][]const u8{
    "Resolving Dependencies",
    "Type Checking",
    "Shared Lowering + Compile-Time Eval",
};

/// A row that splits up time another row already reports.
fn isBreakdownRow(name: []const u8) bool {
    const markers = [_][]const u8{ "Detail", "Steps", "Phases", "(summed)" };
    for (markers) |marker| {
        if (std.mem.indexOf(u8, name, marker) != null) return true;
    }
    return false;
}

/// Sum the phases `roc build --timings` reports into frontend and codegen
/// time. Every phase after the frontend counts as codegen, whatever backend
/// ran: LLVM, the native optimizing backend and the dev backend each report
/// different phase names, and a list of known codegen names silently drops
/// the ones it does not hold.
pub fn parseRocTimings(output: []const u8, wall_ms: f64) CompileTimings {
    var fe: f64 = 0.0;
    var cg: f64 = 0.0;
    var saw_phase = false;

    var lines = std.mem.splitScalar(u8, output, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, " \r");
        if (!std.mem.startsWith(u8, line, phase_row_prefix)) continue;
        const duration = findDuration(line) orelse continue;
        if (duration.start < phase_row_prefix.len) continue;
        const name = std.mem.trim(u8, line[phase_row_prefix.len..duration.start], " ");
        if (name.len == 0 or isBreakdownRow(name)) continue;
        saw_phase = true;
        const is_frontend = for (frontend_phases) |phase| {
            if (std.mem.eql(u8, name, phase)) break true;
        } else false;
        if (is_frontend) fe += duration.ms else cg += duration.ms;
    }

    if (!saw_phase) {
        return .{ .frontend_ms = @max(1.0, wall_ms * 0.5), .codegen_ms = @max(1.0, wall_ms * 0.5), .total_ms = @max(1.0, wall_ms) };
    }
    return .{
        .frontend_ms = @max(1.0, fe),
        .codegen_ms = @max(1.0, cg),
        .total_ms = @max(1.0, fe + cg),
    };
}

pub const TimeAndHwStats = struct {
    rss_bytes: u64 = 0,
    instructions: u64 = 0,
    cycles: u64 = 0,
    branch_misses: u64 = 0,
    alloc_count: u64 = 0,
    alloc_bytes: u64 = 0,
};

pub fn parseTimeAndHwStderr(stderr: []const u8) TimeAndHwStats {
    var out: TimeAndHwStats = .{};
    var lines = std.mem.splitScalar(u8, stderr, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r\n");
        if (line.len == 0) continue;

        // Our Roc platform hosts emit `ROC_ALLOC_STATS|<count>|<bytes>` when ROC_BENCH_ALLOC_STATS=1
        if (std.mem.startsWith(u8, line, "ROC_ALLOC_STATS|")) {
            var it = std.mem.splitScalar(u8, line, '|');
            _ = it.next();
            out.alloc_count = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
            out.alloc_bytes = std.fmt.parseInt(u64, it.next() orelse "0", 10) catch 0;
            continue;
        }

        // macOS `/usr/bin/time -l`:
        //   "     12345678  maximum resident set size"
        //   "     10712700  instructions retired"
        //   "      5733744  cycles elapsed"
        if (std.mem.indexOf(u8, line, "maximum resident set size") != null) {
            var it = std.mem.tokenizeAny(u8, line, " \t");
            if (it.next()) |tok| {
                if (std.fmt.parseInt(u64, tok, 10)) |v| out.rss_bytes = v else |_| {}
            }
            continue;
        }
        if (std.mem.indexOf(u8, line, "instructions retired") != null) {
            var it = std.mem.tokenizeAny(u8, line, " \t");
            if (it.next()) |tok| {
                if (std.fmt.parseInt(u64, tok, 10)) |v| out.instructions = v else |_| {}
            }
            continue;
        }
        if (std.mem.indexOf(u8, line, "cycles elapsed") != null) {
            var it = std.mem.tokenizeAny(u8, line, " \t");
            if (it.next()) |tok| {
                if (std.fmt.parseInt(u64, tok, 10)) |v| out.cycles = v else |_| {}
            }
            continue;
        }

        // Linux `/usr/bin/time -v`: "Maximum resident set size (kbytes): 12345"
        if (std.mem.indexOf(u8, line, "Maximum resident set size") != null) {
            if (std.mem.lastIndexOfScalar(u8, line, ':')) |ci| {
                const rest = std.mem.trim(u8, line[ci + 1 ..], " \t");
                if (std.fmt.parseInt(u64, rest, 10)) |kb| out.rss_bytes = kb * 1024 else |_| {}
            }
            continue;
        }

        // Linux `perf stat -x '|' -e instructions,cycles,branch-misses`:
        //   "1234567||instructions:u|..." or hybrid Intel "1234567||cpu_core/instructions/|..."
        if (std.mem.indexOfScalar(u8, line, '|') != null) {
            var pit = std.mem.splitScalar(u8, line, '|');
            const val_s = std.mem.trim(u8, pit.next() orelse "", " \t");
            _ = pit.next(); // unit
            const ev = std.mem.trim(u8, pit.next() orelse "", " \t");
            if (std.fmt.parseInt(u64, val_s, 10)) |v| {
                if (std.mem.indexOf(u8, ev, "branch-misses") != null) out.branch_misses += v
                else if (std.mem.indexOf(u8, ev, "instructions") != null) out.instructions += v
                else if (std.mem.indexOf(u8, ev, "cycles") != null) out.cycles += v;
            } else |_| {}
        }
    }
    return out;
}

pub fn parseRssBytesFromTimeStderr(stderr: []const u8) u64 {
    return parseTimeAndHwStderr(stderr).rss_bytes;
}

fn safeLogRatio(cand: u64, base: u64) f64 {
    if (cand == 0 or base == 0) return 0.0;
    return @log(@as(f64, @floatFromInt(cand)) / @as(f64, @floatFromInt(base)));
}

pub fn buildRocBinary(
    gpa: Allocator,
    io: Io,
    compiler: Compiler,
    repo_dir: []const u8,
    entry_rel: []const u8,
    out_bin: []const u8,
) !CompileTimings {
    try ensurePlatformHosts(gpa, io);
    // Delete any stale output binary so a failed build can never be mistaken for a fresh one.
    Io.Dir.cwd().deleteFile(io, out_bin) catch {};
    const entry_abs = try std.fs.path.join(gpa, &.{ repo_dir, entry_rel });
    defer gpa.free(entry_abs);
    const out_flag = try std.fmt.allocPrint(gpa, "--output={s}", .{out_bin});
    defer gpa.free(out_flag);
    const opt_flag = try std.fmt.allocPrint(gpa, "--opt={s}", .{compiler.opt});
    defer gpa.free(opt_flag);

    var argv: std.ArrayList([]const u8) = .empty;
    defer argv.deinit(gpa);
    if (builtin.os.tag == .macos) {
        try argv.appendSlice(gpa, &.{ "/usr/bin/time", "-l" });
    } else if (builtin.os.tag == .linux) {
        try argv.appendSlice(gpa, &.{ "/usr/bin/time", "-v" });
    }
    try argv.appendSlice(gpa, &.{ compiler.bin, "build", "--no-cache", opt_flag, roc_target_flag, "--timings", out_flag, entry_abs });

    var clean_env = try buildCleanCompilerEnv(gpa);
    defer clean_env.deinit();

    const t0 = Io.Clock.awake.now(io);
    const res = try std.process.run(gpa, io, .{
        .argv = argv.items,
        .environ_map = &clean_env,
        .stdout_limit = .limited(4 * 1024 * 1024),
        .stderr_limit = .limited(4 * 1024 * 1024),
        .timeout = .{ .duration = .{ .raw = Io.Duration.fromSeconds(300), .clock = .awake } },
    });
    const t1 = Io.Clock.awake.now(io);
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);

    switch (res.term) {
        .exited => |code| if (code != 0 and code != 2) {
            std.debug.print("roc build failed (exit {d}):\n{s}\n{s}\n", .{ code, res.stdout, res.stderr });
            return error.RocBuildFailed;
        },
        else => return error.RocBuildFailed,
    }

    const wall_ms: f64 = @as(f64, @floatFromInt(@max(@as(i96, 1), t1.nanoseconds - t0.nanoseconds))) / 1_000_000.0;
    const timing_src = if (std.mem.indexOf(u8, res.stderr, "Type Checking") != null) res.stderr else res.stdout;
    var ct = parseRocTimings(timing_src, wall_ms);
    ct.wall_ms = wall_ms;
    const hw = parseTimeAndHwStderr(res.stderr);
    ct.compile_rss_bytes = hw.rss_bytes;
    ct.compile_insns = hw.instructions;
    ct.compile_cycles = hw.cycles;
    return ct;
}

/// Build a C baseline binary into `scratch_dir` (rewriting `-o <rel>` when present)
/// so concurrent workers never race in `repo_dir` or leave untracked build artifacts.
/// Returns the absolute (or scratch-relative) path to the built binary.
pub fn buildCBaseline(gpa: Allocator, io: Io, repo_dir: []const u8, cb: manifest_mod.CBaseline, scratch_dir: []const u8) ![]u8 {
    if (cb.build_cmd.len == 0) return error.InvalidCBuildCmd;
    try Io.Dir.cwd().createDirPath(io, scratch_dir);

    var cmd: std.ArrayList([]const u8) = .empty;
    defer cmd.deinit(gpa);
    var scratch_out: ?[]u8 = null;
    errdefer if (scratch_out) |s| gpa.free(s);

    var i: usize = 0;
    while (i < cb.build_cmd.len) : (i += 1) {
        const arg = cb.build_cmd[i];
        if (std.mem.eql(u8, arg, "-o") and i + 1 < cb.build_cmd.len and !std.fs.path.isAbsolute(cb.build_cmd[i + 1])) {
            const base = std.fs.path.basename(cb.build_cmd[i + 1]);
            const out_abs = try std.fs.path.join(gpa, &.{ scratch_dir, base });
            if (scratch_out) |old| gpa.free(old);
            scratch_out = out_abs;
            try cmd.append(gpa, "-o");
            try cmd.append(gpa, out_abs);
            i += 1;
        } else {
            try cmd.append(gpa, arg);
        }
    }

    const res = try std.process.run(gpa, io, .{
        .argv = cmd.items,
        .cwd = .{ .path = repo_dir },
        .timeout = .{ .duration = .{ .raw = Io.Duration.fromSeconds(180), .clock = .awake } },
    });
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);
    switch (res.term) {
        .exited => |code| if (code != 0) {
            std.debug.print("C baseline build failed (exit {d}):\n{s}\n", .{ code, res.stderr });
            return error.CBuildFailed;
        },
        else => return error.CBuildFailed,
    }
    if (scratch_out) |s| return s;
    if (std.fs.path.isAbsolute(cb.bin_path)) {
        return gpa.dupe(u8, cb.bin_path);
    }
    return std.fs.path.join(gpa, &.{ repo_dir, cb.bin_path });
}

/// Run a single untimed Linux `perf stat` pass on a binary to capture hardware counters
/// without nesting `perf` inside `/usr/bin/time -v` (which inflates RSS by 10-30 MiB).
fn runLinuxPerfOnce(
    gpa: Allocator,
    io: Io,
    bin_path: []const u8,
    args: []const []const u8,
    cwd_dir: []const u8,
) TimeAndHwStats {
    if (builtin.os.tag != .linux or !linuxPerfUsable(gpa, io)) return .{};
    var argv: std.ArrayList([]const u8) = .empty;
    defer argv.deinit(gpa);
    argv.appendSlice(gpa, &.{ "/usr/bin/perf", "stat", "-x", "|", "-e", "instructions,cycles,branch-misses", "--", bin_path }) catch return .{};
    for (args) |a| argv.append(gpa, a) catch return .{};
    var env = buildTimedEnv(gpa) catch return .{};
    defer env.deinit();
    const res = std.process.run(gpa, io, .{
        .argv = argv.items,
        .cwd = .{ .path = cwd_dir },
        .environ_map = &env,
        .stdout_limit = .limited(16 * 1024 * 1024),
        .stderr_limit = .limited(2 * 1024 * 1024),
        .timeout = .{ .duration = .{ .raw = Io.Duration.fromSeconds(300), .clock = .awake } },
    }) catch return .{};
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);
    switch (res.term) {
        .exited => |c| if (c != 0) return .{},
        else => return .{},
    }
    return parseTimeAndHwStderr(res.stderr);
}

pub fn runSandboxedOnce(
    gpa: Allocator,
    io: Io,
    bin_path: []const u8,
    args: []const []const u8,
    cwd_dir: []const u8,
    use_network_sandbox: bool,
    collect_alloc_stats: bool,
) !ExecMeasurement {
    var argv: std.ArrayList([]const u8) = .empty;
    defer argv.deinit(gpa);

    const sandbox_active = use_network_sandbox and !disable_sandbox;
    if (builtin.os.tag == .macos) {
        // Place sandbox-exec OUTSIDE `/usr/bin/time -l` so `time -l` measures ONLY
        // the benchmark process's RSS, instructions, and cycles (never sandbox-exec).
        if (sandbox_active) {
            try argv.append(gpa, "/usr/bin/sandbox-exec");
            try argv.append(gpa, "-p");
            try argv.append(gpa, "(version 1)(allow default)(deny network*)");
        }
        try argv.append(gpa, "/usr/bin/time");
        try argv.append(gpa, "-l");
    } else if (builtin.os.tag == .linux) {
        // Never nest `perf stat` inside `/usr/bin/time -v` (adds 10-30 MiB RSS).
        // Hardware counters on Linux are collected separately via `runLinuxPerfOnce`.
        try argv.append(gpa, "/usr/bin/time");
        try argv.append(gpa, "-v");
    }

    try argv.append(gpa, bin_path);
    for (args) |a| try argv.append(gpa, a);

    var timed_env = try buildTimedEnv(gpa);
    defer timed_env.deinit();
    if (collect_alloc_stats) {
        try timed_env.put("ROC_BENCH_ALLOC_STATS", "1");
    }

    const t0 = Io.Clock.awake.now(io);
    const res = try std.process.run(gpa, io, .{
        .argv = argv.items,
        .cwd = .{ .path = cwd_dir },
        .environ_map = &timed_env,
        .stdout_limit = .limited(16 * 1024 * 1024),
        .stderr_limit = .limited(2 * 1024 * 1024),
        .timeout = .{ .duration = .{ .raw = Io.Duration.fromSeconds(300), .clock = .awake } },
    });
    const t1 = Io.Clock.awake.now(io);
    defer gpa.free(res.stderr);

    switch (res.term) {
        .exited => |code| if (code != 0) {
            gpa.free(res.stdout);
            if (sandbox_active and builtin.os.tag == .macos and std.mem.indexOf(u8, res.stderr, "sandbox-exec") != null) {
                std.debug.print("sandbox-exec failed (if running inside an outer sandbox, pass --no-sandbox explicitly):\n{s}\n", .{res.stderr});
                return error.SandboxExecFailed;
            }
            return error.BenchmarkExecFailed;
        },
        else => {
            gpa.free(res.stdout);
            return error.BenchmarkExecFailed;
        },
    }

    const ns: u64 = @intCast(@max(@as(i96, 1), t1.nanoseconds - t0.nanoseconds));
    const hw = parseTimeAndHwStderr(res.stderr);
    return .{
        .runtime_ns = ns,
        .peak_rss_bytes = hw.rss_bytes,
        .stdout_blake3 = crypto.blake3Hex(res.stdout),
        .stdout_text = res.stdout,
        .alloc_count = hw.alloc_count,
        .alloc_bytes = hw.alloc_bytes,
        .instructions = hw.instructions,
        .cycles = hw.cycles,
        .branch_misses = hw.branch_misses,
    };
}

fn runRocCommandTimed(
    gpa: Allocator,
    io: Io,
    compiler: Compiler,
    subcmd: []const u8,
    /// `roc check` generates no code and takes no `--opt`.
    with_opt: bool,
    entry_path: []const u8,
) !struct { ms: f64, blake3: [64]u8, summary: []u8 } {
    const opt_flag = try std.fmt.allocPrint(gpa, "--opt={s}", .{compiler.opt});
    defer gpa.free(opt_flag);
    var argv: std.ArrayList([]const u8) = .empty;
    defer argv.deinit(gpa);
    try argv.append(gpa, compiler.bin);
    try argv.append(gpa, subcmd);
    try argv.append(gpa, "--no-cache");
    if (with_opt) try argv.append(gpa, opt_flag);
    try argv.append(gpa, entry_path);

    var clean_env = try buildCleanCompilerEnv(gpa);
    defer clean_env.deinit();

    const t0 = Io.Clock.awake.now(io);
    const res = try std.process.run(gpa, io, .{
        .argv = argv.items,
        .environ_map = &clean_env,
        .stdout_limit = .limited(4 * 1024 * 1024),
        .stderr_limit = .limited(4 * 1024 * 1024),
        .timeout = .{ .duration = .{ .raw = Io.Duration.fromSeconds(300), .clock = .awake } },
    });
    const t1 = Io.Clock.awake.now(io);
    defer gpa.free(res.stdout);
    defer gpa.free(res.stderr);

    switch (res.term) {
        .exited => |code| if (code != 0 and code != 2) {
            std.debug.print("roc {s} failed (exit {d}):\n{s}\n{s}\n", .{ subcmd, code, res.stdout, res.stderr });
            return error.RocBuildFailed;
        },
        else => return error.RocBuildFailed,
    }

    const ms: f64 = @as(f64, @floatFromInt(@max(@as(i96, 1), t1.nanoseconds - t0.nanoseconds))) / 1_000_000.0;
    // Extract canonical summary line (e.g., "All (N) tests passed" or "No errors found")
    var summary: []const u8 = "ok";
    const combined = if (res.stdout.len > 0) res.stdout else res.stderr;
    var it = std.mem.splitScalar(u8, combined, '\n');
    while (it.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r\n");
        if (std.mem.indexOf(u8, line, "tests passed") != null) {
            if (std.mem.indexOf(u8, line, " in ")) |in_idx| {
                summary = line[0..in_idx];
            } else {
                summary = line;
            }
            break;
        }
        if (std.mem.startsWith(u8, line, "No errors found")) {
            summary = "No errors found";
            break;
        }
    }
    return .{
        .ms = ms,
        .blake3 = crypto.blake3Hex(summary),
        .summary = try gpa.dupe(u8, summary),
    };
}

const CompilePair = struct {
    /// Mean over the build pairs of log(cand / ref).
    fe: LogRatios,
    cg: LogRatios,
    wall: LogRatios,
    insns: LogRatios,
    compile_rss: LogRatios,
    /// Mean timings of each compiler's timed builds.
    ref: CompileTimings,
    cand: CompileTimings,
};

/// Time `num_pairs` builds of the benchmark with each compiler, alternating
/// which one goes first.
fn timeBuildsInterleaved(
    gpa: Allocator,
    io: Io,
    cand: Compiler,
    ref: Compiler,
    repo_dir: []const u8,
    entry_rel: []const u8,
    cand_out: []const u8,
    ref_out: []const u8,
    num_pairs: u64,
) !CompilePair {
    _ = try buildRocBinary(gpa, io, ref, repo_dir, entry_rel, ref_out);
    _ = try buildRocBinary(gpa, io, cand, repo_dir, entry_rel, cand_out);

    const pairs = @max(@as(u64, 1), num_pairs);
    var fe: LogRatios = .{};
    var cg: LogRatios = .{};
    var wall: LogRatios = .{};
    var insns: LogRatios = .{};
    var compile_rss: LogRatios = .{};
    var ref_sum: CompileTimings = .{ .frontend_ms = 0.0, .codegen_ms = 0.0, .total_ms = 0.0 };
    var cand_sum: CompileTimings = .{ .frontend_ms = 0.0, .codegen_ms = 0.0, .total_ms = 0.0 };
    for (0..pairs) |i| {
        const cand_first = (i % 2) == 1;
        var t_ref: CompileTimings = undefined;
        var t_cand: CompileTimings = undefined;
        if (cand_first) {
            t_cand = try buildRocBinary(gpa, io, cand, repo_dir, entry_rel, cand_out);
            t_ref = try buildRocBinary(gpa, io, ref, repo_dir, entry_rel, ref_out);
        } else {
            t_ref = try buildRocBinary(gpa, io, ref, repo_dir, entry_rel, ref_out);
            t_cand = try buildRocBinary(gpa, io, cand, repo_dir, entry_rel, cand_out);
        }

        fe.add(@log(t_cand.frontend_ms / t_ref.frontend_ms));
        cg.add(@log(t_cand.codegen_ms / t_ref.codegen_ms));
        wall.add(@log(t_cand.wall_ms / t_ref.wall_ms));
        insns.add(safeLogRatio(t_cand.compile_insns, t_ref.compile_insns));
        compile_rss.add(safeLogRatio(t_cand.compile_rss_bytes, t_ref.compile_rss_bytes));
        addTimings(&ref_sum, t_ref);
        addTimings(&cand_sum, t_cand);
    }

    return .{
        .fe = fe,
        .cg = cg,
        .wall = wall,
        .insns = insns,
        .compile_rss = compile_rss,
        .ref = meanTimings(ref_sum, pairs),
        .cand = meanTimings(cand_sum, pairs),
    };
}

fn addTimings(sum: *CompileTimings, t: CompileTimings) void {
    sum.frontend_ms += t.frontend_ms;
    sum.codegen_ms += t.codegen_ms;
    sum.total_ms += t.total_ms;
    sum.wall_ms += t.wall_ms;
    sum.compile_rss_bytes += t.compile_rss_bytes;
    sum.compile_insns += t.compile_insns;
    sum.compile_cycles += t.compile_cycles;
}

fn meanTimings(sum: CompileTimings, n: u64) CompileTimings {
    const nf: f64 = @floatFromInt(n);
    return .{
        .frontend_ms = sum.frontend_ms / nf,
        .codegen_ms = sum.codegen_ms / nf,
        .total_ms = sum.total_ms / nf,
        .wall_ms = sum.wall_ms / nf,
        .compile_rss_bytes = sum.compile_rss_bytes / n,
        .compile_insns = sum.compile_insns / n,
        .compile_cycles = sum.compile_cycles / n,
    };
}

/// Run an interleaved paired A/B benchmark of two Roc compilers (cand vs ref) on a repo.
/// Dispatches cleanly by `m.mode` ("app" | "test" | "check").
/// When `skip_runtime_if_same_code` is true (A/B PR comparison) and the emitted `.text`
/// machine code sections have identical BLAKE3 digests, Stage 0 exact gating skips
/// redundant runtime execution and reports exact `y_rt = 0, y_rss = 0, same_code = true`.
pub fn runInterleavedRocPair(
    gpa: Allocator,
    io: Io,
    cand: Compiler,
    ref: Compiler,
    repo_dir: []const u8,
    m: manifest_mod.Manifest,
    num_pairs: u64,
    scratch_dir: []const u8,
    skip_runtime_if_same_code: bool,
) !PairResult {
    try prepareExternalSource(gpa, io, repo_dir, m);

    if (std.mem.eql(u8, m.mode, "check") or std.mem.eql(u8, m.mode, "test")) {
        const is_test = std.mem.eql(u8, m.mode, "test");
        const entry_abs = try std.fs.path.join(gpa, &.{ repo_dir, m.roc_entry });
        defer gpa.free(entry_abs);
        const subcmd: []const u8 = if (is_test) "test" else "check";

        // 1 untimed warmup pair to warm filesystem/dyld caches
        {
            const wr = try runRocCommandTimed(gpa, io, ref, subcmd, is_test, entry_abs);
            defer gpa.free(wr.summary);
            const wc = try runRocCommandTimed(gpa, io, cand, subcmd, is_test, entry_abs);
            defer gpa.free(wc.summary);
            if (!std.mem.eql(u8, &wr.blake3, &wc.blake3)) return error.Miscompile;
        }

        var whole: LogRatios = .{};
        var sum_ref: f64 = 0.0;
        var sum_cand: f64 = 0.0;
        var expected_hash: [64]u8 = undefined;
        const pairs = @max(@as(u64, 1), num_pairs);

        for (0..pairs) |i| {
            const first_cand = (i % 2) == 1;
            var rr_summary: []u8 = undefined;
            var rc_summary: []u8 = undefined;
            var rr_ms: f64 = 0.0;
            var rc_ms: f64 = 0.0;
            var rr_hash: [64]u8 = undefined;
            var rc_hash: [64]u8 = undefined;
            if (first_cand) {
                const rc = try runRocCommandTimed(gpa, io, cand, subcmd, is_test, entry_abs);
                rc_summary = rc.summary;
                errdefer gpa.free(rc_summary);
                const rr = try runRocCommandTimed(gpa, io, ref, subcmd, is_test, entry_abs);
                rr_summary = rr.summary;
                rc_ms = rc.ms;
                rr_ms = rr.ms;
                rc_hash = rc.blake3;
                rr_hash = rr.blake3;
            } else {
                const rr = try runRocCommandTimed(gpa, io, ref, subcmd, is_test, entry_abs);
                rr_summary = rr.summary;
                errdefer gpa.free(rr_summary);
                const rc = try runRocCommandTimed(gpa, io, cand, subcmd, is_test, entry_abs);
                rc_summary = rc.summary;
                rc_ms = rc.ms;
                rr_ms = rr.ms;
                rc_hash = rc.blake3;
                rr_hash = rr.blake3;
            }
            defer gpa.free(rr_summary);
            defer gpa.free(rc_summary);

            if (!std.mem.eql(u8, &rr_hash, &rc_hash)) return error.Miscompile;
            if (i == 0) {
                expected_hash = rc_hash;
            } else if (!std.mem.eql(u8, &rc_hash, &expected_hash)) {
                return error.NonDeterministicOutput;
            }
            whole.add(@log(rc_ms / rr_ms));
            sum_ref += rr_ms;
            sum_cand += rc_ms;
        }
        const pf: f64 = @floatFromInt(pairs);
        const mean_log = whole.mean();
        return .{
            .y_fe = if (is_test) 0.0 else mean_log,
            .y_cg = 0.0,
            .y_rt = if (is_test) mean_log else 0.0,
            .se_fe = if (is_test) 0.0 else whole.widenedStdErr(),
            .se_cg = 0.0,
            .se_rt = if (is_test) whole.widenedStdErr() else 0.0,
            .y_rss = 0.0,
            .y_text = 0.0,
            .same_code = !is_test,
            .stdout_blake3 = expected_hash,
            .base_runtime_ms = sum_ref / pf,
            .cand_runtime_ms = sum_cand / pf,
            .base_rss_kb = 0,
            .cand_rss_kb = 0,
        };
    }

    try Io.Dir.cwd().createDirPath(io, scratch_dir);
    const ref_out = try std.fs.path.join(gpa, &.{ scratch_dir, "bench_ref" });
    defer gpa.free(ref_out);
    const cand_out = try std.fs.path.join(gpa, &.{ scratch_dir, "bench_cand" });
    defer gpa.free(cand_out);

    const ct = try timeBuildsInterleaved(gpa, io, cand, ref, repo_dir, m.roc_entry, cand_out, ref_out, num_pairs);
    const ct_ref = ct.ref;
    const ct_cand = ct.cand;

    const ref_code = try inspectCodeSection(gpa, io, ref_out);
    const cand_code = try inspectCodeSection(gpa, io, cand_out);
    const same_code = std.mem.eql(u8, &ref_code.code_blake3, &cand_code.code_blake3);
    const y_text = safeLogRatio(cand_code.text_bytes, ref_code.text_bytes);
    const y_bin_size = safeLogRatio(cand_code.total_bytes, ref_code.total_bytes);
    const y_compile_rss = ct.compile_rss.mean();

    // Stage 0 Exact Gate: identical emitted loadable code+data sections on a candidate PR
    // proves runtime & RSS deltas are zero — skip runtime execution completely.
    if (skip_runtime_if_same_code and same_code) {
        return .{
            .y_fe = ct.fe.mean(),
            .y_cg = ct.cg.mean(),
            .y_ct_wall = ct.wall.mean(),
            .y_ct_insns = ct.insns.mean(),
            .se_fe = ct.fe.widenedStdErr(),
            .se_cg = ct.cg.widenedStdErr(),
            .se_ct_wall = ct.wall.widenedStdErr(),
            .base_ct_wall_ms = ct_ref.wall_ms,
            .cand_ct_wall_ms = ct_cand.wall_ms,
            .y_rt = 0.0,
            .y_rss = 0.0,
            .y_text = 0.0,
            .y_bin_size = y_bin_size,
            .y_compile_rss = y_compile_rss,
            .same_code = true,
            .stdout_blake3 = cand_code.code_blake3,
            .base_ct_ms = ct_ref.total_ms,
            .cand_ct_ms = ct_cand.total_ms,
            .base_compile_rss_kb = ct_ref.compile_rss_bytes / 1024,
            .cand_compile_rss_kb = ct_cand.compile_rss_bytes / 1024,
            .base_runtime_ms = 0.0,
            .cand_runtime_ms = 0.0,
            .base_rss_kb = 0,
            .cand_rss_kb = 0,
            .base_text_bytes = ref_code.text_bytes,
            .cand_text_bytes = cand_code.text_bytes,
            .base_bin_bytes = ref_code.total_bytes,
            .cand_bin_bytes = cand_code.total_bytes,
        };
    }

    // Warmup + determinism & miscompile verification + deterministic alloc stats.
    // Track ref and cand hashes separately so `float_rel_tol > 0` works across Roc pairs.
    var expected_cand_hash: [64]u8 = undefined;
    var expected_ref_hash: [64]u8 = undefined;
    var agreed_via_tol = false;
    var default_stdout: ?[]u8 = null;
    defer if (default_stdout) |s| gpa.free(s);
    var ref_allocs: u64 = 0;
    var cand_allocs: u64 = 0;
    var ref_alloc_bytes: u64 = 0;
    var cand_alloc_bytes: u64 = 0;

    for (0..@max(@as(u64, 1), m.warmup_runs)) |_| {
        const wr = try runSandboxedOnce(gpa, io, ref_out, m.run_args, repo_dir, true, true);
        defer wr.deinit(gpa);
        const wc = try runSandboxedOnce(gpa, io, cand_out, m.run_args, repo_dir, true, true);
        defer wc.deinit(gpa);
        if (m.expected_stdout_blake3.len > 0) {
            if (!std.mem.eql(u8, &wr.stdout_blake3, m.expected_stdout_blake3)) return error.ReferenceOutputMismatch;
            if (!std.mem.eql(u8, &wc.stdout_blake3, m.expected_stdout_blake3)) return error.Miscompile;
        }
        const mk = compareOutputs(wr.stdout_text, wc.stdout_text, m.float_rel_tol);
        if (mk == .diff) return error.Miscompile;
        if (mk == .tol) agreed_via_tol = true;
        expected_ref_hash = wr.stdout_blake3;
        expected_cand_hash = wc.stdout_blake3;
        ref_allocs = wr.alloc_count;
        cand_allocs = wc.alloc_count;
        ref_alloc_bytes = wr.alloc_bytes;
        cand_alloc_bytes = wc.alloc_bytes;
        if (default_stdout == null) default_stdout = try gpa.dupe(u8, wc.stdout_text);
    }

    // Perturbed input verification (anti-CTFE check)
    var perturbed_ok = false;
    if (m.perturbed_args.len > 0) {
        const pr = try runSandboxedOnce(gpa, io, ref_out, m.perturbed_args, repo_dir, true, false);
        defer pr.deinit(gpa);
        const pc = try runSandboxedOnce(gpa, io, cand_out, m.perturbed_args, repo_dir, true, false);
        defer pc.deinit(gpa);
        if (compareOutputs(pr.stdout_text, pc.stdout_text, m.float_rel_tol) == .diff) return error.Miscompile;
        if (default_stdout) |ds| {
            perturbed_ok = compareOutputs(ds, pc.stdout_text, 0.0) != .exact;
        }
    }

    // Optional separate Linux perf stat pass (never nested inside /usr/bin/time -v)
    const linux_perf_ref = runLinuxPerfOnce(gpa, io, ref_out, m.run_args, repo_dir);
    const linux_perf_cand = runLinuxPerfOnce(gpa, io, cand_out, m.run_args, repo_dir);

    var rt: LogRatios = .{};
    var rss: LogRatios = .{};
    var sum_log_insns: f64 = 0.0;
    var sum_log_cycles: f64 = 0.0;
    var sum_log_bmiss: f64 = 0.0;
    var sum_ref_ms: f64 = 0.0;
    var sum_cand_ms: f64 = 0.0;
    var sum_ref_rss: u64 = 0;
    var sum_cand_rss: u64 = 0;
    var sum_ref_insns: u64 = 0;
    var sum_cand_insns: u64 = 0;
    var sum_ref_cycles: u64 = 0;
    var sum_cand_cycles: u64 = 0;
    var sum_ref_bmiss: u64 = 0;
    var sum_cand_bmiss: u64 = 0;

    const pairs = @max(@as(u64, 1), num_pairs);
    for (0..pairs) |i| {
        const first_cand = (i % 2) == 1;
        var m_ref_final: ExecMeasurement = undefined;
        var m_cand: ExecMeasurement = undefined;
        if (first_cand) {
            m_cand = try runSandboxedOnce(gpa, io, cand_out, m.run_args, repo_dir, true, false);
            errdefer m_cand.deinit(gpa);
            m_ref_final = try runSandboxedOnce(gpa, io, ref_out, m.run_args, repo_dir, true, false);
        } else {
            m_ref_final = try runSandboxedOnce(gpa, io, ref_out, m.run_args, repo_dir, true, false);
            errdefer m_ref_final.deinit(gpa);
            m_cand = try runSandboxedOnce(gpa, io, cand_out, m.run_args, repo_dir, true, false);
        }
        defer m_cand.deinit(gpa);
        defer m_ref_final.deinit(gpa);

        if (!std.mem.eql(u8, &m_cand.stdout_blake3, &expected_cand_hash)) return error.Miscompile;
        if (!std.mem.eql(u8, &m_ref_final.stdout_blake3, &expected_ref_hash)) return error.NonDeterministicOutput;

        const rt_ref: f64 = @floatFromInt(m_ref_final.runtime_ns);
        const rt_cand: f64 = @floatFromInt(m_cand.runtime_ns);

        rt.add(@log(rt_cand / rt_ref));
        if (m_ref_final.peak_rss_bytes > 0 and m_cand.peak_rss_bytes > 0) {
            const rss_ref: f64 = @floatFromInt(m_ref_final.peak_rss_bytes);
            const rss_cand: f64 = @floatFromInt(m_cand.peak_rss_bytes);
            rss.add(@log(rss_cand / rss_ref));
        }
        sum_log_insns += safeLogRatio(m_cand.instructions, m_ref_final.instructions);
        sum_log_cycles += safeLogRatio(m_cand.cycles, m_ref_final.cycles);
        sum_log_bmiss += safeLogRatio(m_cand.branch_misses, m_ref_final.branch_misses);
        sum_ref_ms += rt_ref / 1_000_000.0;
        sum_cand_ms += rt_cand / 1_000_000.0;
        sum_ref_rss += m_ref_final.peak_rss_bytes / 1024;
        sum_cand_rss += m_cand.peak_rss_bytes / 1024;
        sum_ref_insns += m_ref_final.instructions;
        sum_cand_insns += m_cand.instructions;
        sum_ref_cycles += m_ref_final.cycles;
        sum_cand_cycles += m_cand.cycles;
        sum_ref_bmiss += m_ref_final.branch_misses;
        sum_cand_bmiss += m_cand.branch_misses;
    }

    const pf: f64 = @floatFromInt(pairs);
    const base_insns_final = if (sum_ref_insns > 0) sum_ref_insns / pairs else linux_perf_ref.instructions;
    const cand_insns_final = if (sum_cand_insns > 0) sum_cand_insns / pairs else linux_perf_cand.instructions;
    const base_cycles_final = if (sum_ref_cycles > 0) sum_ref_cycles / pairs else linux_perf_ref.cycles;
    const cand_cycles_final = if (sum_cand_cycles > 0) sum_cand_cycles / pairs else linux_perf_cand.cycles;
    const base_bmiss_final = if (sum_ref_bmiss > 0) sum_ref_bmiss / pairs else linux_perf_ref.branch_misses;
    const cand_bmiss_final = if (sum_cand_bmiss > 0) sum_cand_bmiss / pairs else linux_perf_cand.branch_misses;
    const y_insns_final = if (sum_ref_insns > 0 and sum_cand_insns > 0) sum_log_insns / pf else safeLogRatio(cand_insns_final, base_insns_final);
    const y_cycles_final = if (sum_ref_cycles > 0 and sum_cand_cycles > 0) sum_log_cycles / pf else safeLogRatio(cand_cycles_final, base_cycles_final);
    const y_bmiss_final = if (sum_ref_bmiss > 0 and sum_cand_bmiss > 0) sum_log_bmiss / pf else safeLogRatio(cand_bmiss_final, base_bmiss_final);

    return .{
        .y_fe = ct.fe.mean(),
        .y_cg = ct.cg.mean(),
        .y_ct_wall = ct.wall.mean(),
        .y_ct_insns = ct.insns.mean(),
        .se_fe = ct.fe.widenedStdErr(),
        .se_cg = ct.cg.widenedStdErr(),
        .se_ct_wall = ct.wall.widenedStdErr(),
        .se_rt = rt.widenedStdErr(),
        .se_rss = rss.widenedStdErr(),
        .base_ct_wall_ms = ct_ref.wall_ms,
        .cand_ct_wall_ms = ct_cand.wall_ms,
        .y_rt = rt.mean(),
        .y_rss = rss.mean(),
        .y_text = y_text,
        .y_bin_size = y_bin_size,
        .y_compile_rss = y_compile_rss,
        .y_allocs = safeLogRatio(cand_allocs, ref_allocs),
        .y_alloc_bytes = safeLogRatio(cand_alloc_bytes, ref_alloc_bytes),
        .y_insns = y_insns_final,
        .y_cycles = y_cycles_final,
        .y_branch_misses = y_bmiss_final,
        .same_code = same_code,
        .stdout_blake3 = expected_cand_hash,
        .base_ct_ms = ct_ref.total_ms,
        .cand_ct_ms = ct_cand.total_ms,
        .base_compile_rss_kb = ct_ref.compile_rss_bytes / 1024,
        .cand_compile_rss_kb = ct_cand.compile_rss_bytes / 1024,
        .base_runtime_ms = sum_ref_ms / pf,
        .cand_runtime_ms = sum_cand_ms / pf,
        .base_rss_kb = sum_ref_rss / pairs,
        .cand_rss_kb = sum_cand_rss / pairs,
        .base_text_bytes = ref_code.text_bytes,
        .cand_text_bytes = cand_code.text_bytes,
        .base_bin_bytes = ref_code.total_bytes,
        .cand_bin_bytes = cand_code.total_bytes,
        .base_allocs = ref_allocs,
        .cand_allocs = cand_allocs,
        .base_alloc_bytes = ref_alloc_bytes,
        .cand_alloc_bytes = cand_alloc_bytes,
        .base_insns = base_insns_final,
        .cand_insns = cand_insns_final,
        .base_cycles = base_cycles_final,
        .cand_cycles = cand_cycles_final,
        .base_branch_misses = base_bmiss_final,
        .cand_branch_misses = cand_bmiss_final,
        .agreed_via_tol = agreed_via_tol,
        .perturbed_ok = perturbed_ok,
    };
}

/// Run an interleaved paired benchmark comparing a Roc compiler directly against
/// a C baseline (`IdiomaticC` or `TunedC`). Returns log(Roc / C).
pub fn runInterleavedVsCBaseline(
    gpa: Allocator,
    io: Io,
    roc: Compiler,
    repo_dir: []const u8,
    m: manifest_mod.Manifest,
    cb: manifest_mod.CBaseline,
    num_pairs: u64,
    scratch_dir: []const u8,
) !PairResult {
    try prepareExternalSource(gpa, io, repo_dir, m);
    try Io.Dir.cwd().createDirPath(io, scratch_dir);
    const roc_out = try std.fs.path.join(gpa, &.{ scratch_dir, "bench_roc_vsc" });
    defer gpa.free(roc_out);

    const ct_roc = try buildRocBinary(gpa, io, roc, repo_dir, m.roc_entry, roc_out);
    const c_bin = try buildCBaseline(gpa, io, repo_dir, cb, scratch_dir);
    defer gpa.free(c_bin);

    const roc_code = try inspectCodeSection(gpa, io, roc_out);
    const c_code = try inspectCodeSection(gpa, io, c_bin);

    var expected_hash: [64]u8 = undefined;
    var expected_c_hash: [64]u8 = undefined;
    var agreed_via_tol = false;
    var roc_allocs: u64 = 0;
    var roc_alloc_bytes: u64 = 0;

    for (0..@max(@as(u64, 1), m.warmup_runs)) |_| {
        const mc = try runSandboxedOnce(gpa, io, c_bin, cb.run_args, repo_dir, true, false);
        defer mc.deinit(gpa);
        const mr = try runSandboxedOnce(gpa, io, roc_out, m.run_args, repo_dir, true, true);
        defer mr.deinit(gpa);
        if (m.expected_stdout_blake3.len > 0) {
            if (!std.mem.eql(u8, &mr.stdout_blake3, m.expected_stdout_blake3)) return error.Miscompile;
        }
        const match_kind = compareOutputs(mc.stdout_text, mr.stdout_text, m.float_rel_tol);
        if (match_kind == .diff) {
            std.debug.print("C vs Roc output diff on {s}:\n  C  : {s}\n  Roc: {s}\n", .{ m.name, mc.stdout_text, mr.stdout_text });
            return error.Miscompile;
        }
        if (match_kind == .tol) agreed_via_tol = true;
        expected_hash = mr.stdout_blake3;
        expected_c_hash = mc.stdout_blake3;
        roc_allocs = mr.alloc_count;
        roc_alloc_bytes = mr.alloc_bytes;
    }

    var perturbed_ok = false;
    if (m.perturbed_args.len > 0) {
        const pc = try runSandboxedOnce(gpa, io, c_bin, m.perturbed_args, repo_dir, true, false);
        defer pc.deinit(gpa);
        const pr = try runSandboxedOnce(gpa, io, roc_out, m.perturbed_args, repo_dir, true, false);
        defer pr.deinit(gpa);
        const pmatch = compareOutputs(pc.stdout_text, pr.stdout_text, m.float_rel_tol);
        if (pmatch == .diff) {
            std.debug.print("C vs Roc PERTURBED output diff on {s}:\n  C  : {s}\n  Roc: {s}\n", .{ m.name, pc.stdout_text, pr.stdout_text });
            return error.Miscompile;
        }
        if (pmatch == .tol) agreed_via_tol = true;
        perturbed_ok = !std.mem.eql(u8, &pc.stdout_blake3, &expected_c_hash);
    }

    const linux_perf_c = runLinuxPerfOnce(gpa, io, c_bin, cb.run_args, repo_dir);
    const linux_perf_roc = runLinuxPerfOnce(gpa, io, roc_out, m.run_args, repo_dir);

    var rt: LogRatios = .{};
    var rss: LogRatios = .{};
    var sum_log_insns: f64 = 0.0;
    var sum_log_cycles: f64 = 0.0;
    var sum_log_bmiss: f64 = 0.0;
    var sum_c_ms: f64 = 0.0;
    var sum_roc_ms: f64 = 0.0;
    var sum_c_rss: u64 = 0;
    var sum_roc_rss: u64 = 0;
    var sum_c_insns: u64 = 0;
    var sum_roc_insns: u64 = 0;
    var sum_c_cycles: u64 = 0;
    var sum_roc_cycles: u64 = 0;
    var sum_c_bmiss: u64 = 0;
    var sum_roc_bmiss: u64 = 0;

    const pairs = @max(@as(u64, 1), num_pairs);
    for (0..pairs) |i| {
        const first_roc = (i % 2) == 1;
        var mc: ExecMeasurement = undefined;
        var mr: ExecMeasurement = undefined;
        if (first_roc) {
            mr = try runSandboxedOnce(gpa, io, roc_out, m.run_args, repo_dir, true, false);
            errdefer mr.deinit(gpa);
            mc = try runSandboxedOnce(gpa, io, c_bin, cb.run_args, repo_dir, true, false);
        } else {
            mc = try runSandboxedOnce(gpa, io, c_bin, cb.run_args, repo_dir, true, false);
            errdefer mc.deinit(gpa);
            mr = try runSandboxedOnce(gpa, io, roc_out, m.run_args, repo_dir, true, false);
        }
        defer mr.deinit(gpa);
        defer mc.deinit(gpa);

        if (!std.mem.eql(u8, &mr.stdout_blake3, &expected_hash)) return error.Miscompile;
        if (!std.mem.eql(u8, &mc.stdout_blake3, &expected_c_hash)) return error.CBaselineOutputMismatch;

        const rt_c: f64 = @floatFromInt(mc.runtime_ns);
        const rt_r: f64 = @floatFromInt(mr.runtime_ns);

        rt.add(@log(rt_r / rt_c));
        if (mc.peak_rss_bytes > 0 and mr.peak_rss_bytes > 0) {
            const rss_c: f64 = @floatFromInt(mc.peak_rss_bytes);
            const rss_r: f64 = @floatFromInt(mr.peak_rss_bytes);
            rss.add(@log(rss_r / rss_c));
        }
        sum_log_insns += safeLogRatio(mr.instructions, mc.instructions);
        sum_log_cycles += safeLogRatio(mr.cycles, mc.cycles);
        sum_log_bmiss += safeLogRatio(mr.branch_misses, mc.branch_misses);
        sum_c_ms += rt_c / 1_000_000.0;
        sum_roc_ms += rt_r / 1_000_000.0;
        sum_c_rss += mc.peak_rss_bytes / 1024;
        sum_roc_rss += mr.peak_rss_bytes / 1024;
        sum_c_insns += mc.instructions;
        sum_roc_insns += mr.instructions;
        sum_c_cycles += mc.cycles;
        sum_roc_cycles += mr.cycles;
        sum_c_bmiss += mc.branch_misses;
        sum_roc_bmiss += mr.branch_misses;
    }

    const pf: f64 = @floatFromInt(pairs);
    const base_insns_final = if (sum_c_insns > 0) sum_c_insns / pairs else linux_perf_c.instructions;
    const cand_insns_final = if (sum_roc_insns > 0) sum_roc_insns / pairs else linux_perf_roc.instructions;
    const base_cycles_final = if (sum_c_cycles > 0) sum_c_cycles / pairs else linux_perf_c.cycles;
    const cand_cycles_final = if (sum_roc_cycles > 0) sum_roc_cycles / pairs else linux_perf_roc.cycles;
    const base_bmiss_final = if (sum_c_bmiss > 0) sum_c_bmiss / pairs else linux_perf_c.branch_misses;
    const cand_bmiss_final = if (sum_roc_bmiss > 0) sum_roc_bmiss / pairs else linux_perf_roc.branch_misses;
    const y_insns_final = if (sum_c_insns > 0 and sum_roc_insns > 0) sum_log_insns / pf else safeLogRatio(cand_insns_final, base_insns_final);
    const y_cycles_final = if (sum_c_cycles > 0 and sum_roc_cycles > 0) sum_log_cycles / pf else safeLogRatio(cand_cycles_final, base_cycles_final);
    const y_bmiss_final = if (sum_c_bmiss > 0 and sum_roc_bmiss > 0) sum_log_bmiss / pf else safeLogRatio(cand_bmiss_final, base_bmiss_final);

    return .{
        .y_fe = 0.0,
        .y_cg = 0.0,
        .y_rt = rt.mean(),
        .y_rss = rss.mean(),
        .se_rt = rt.widenedStdErr(),
        .se_rss = rss.widenedStdErr(),
        .y_text = safeLogRatio(roc_code.text_bytes, c_code.text_bytes),
        .y_bin_size = safeLogRatio(roc_code.total_bytes, c_code.total_bytes),
        .y_insns = y_insns_final,
        .y_cycles = y_cycles_final,
        .y_branch_misses = y_bmiss_final,
        .stdout_blake3 = expected_hash,
        .base_ct_ms = ct_roc.total_ms,
        .cand_ct_ms = ct_roc.total_ms,
        .base_compile_rss_kb = ct_roc.compile_rss_bytes / 1024,
        .cand_compile_rss_kb = ct_roc.compile_rss_bytes / 1024,
        .base_runtime_ms = sum_c_ms / pf,
        .cand_runtime_ms = sum_roc_ms / pf,
        .base_rss_kb = sum_c_rss / pairs,
        .cand_rss_kb = sum_roc_rss / pairs,
        .base_text_bytes = c_code.text_bytes,
        .cand_text_bytes = roc_code.text_bytes,
        .base_bin_bytes = c_code.total_bytes,
        .cand_bin_bytes = roc_code.total_bytes,
        .base_allocs = 0,
        .cand_allocs = roc_allocs,
        .base_alloc_bytes = 0,
        .cand_alloc_bytes = roc_alloc_bytes,
        .base_insns = base_insns_final,
        .cand_insns = cand_insns_final,
        .base_cycles = base_cycles_final,
        .cand_cycles = cand_cycles_final,
        .base_branch_misses = base_bmiss_final,
        .cand_branch_misses = cand_bmiss_final,
        .agreed_via_tol = agreed_via_tol,
        .perturbed_ok = perturbed_ok,
    };
}

pub fn runInterleavedVsC(
    gpa: Allocator,
    io: Io,
    roc: Compiler,
    repo_dir: []const u8,
    m: manifest_mod.Manifest,
    num_pairs: u64,
    scratch_dir: []const u8,
) !PairResult {
    const cb = m.c_baseline orelse return error.NoCBaseline;
    return runInterleavedVsCBaseline(gpa, io, roc, repo_dir, m, cb, num_pairs, scratch_dir);
}

test "parseRocTimings extracts frontend and codegen phases cleanly" {
    const testing = std.testing;
    const sample =
        \\  ✓ Resolving Dependencies                        2ms, RSS 11MB - 12MB
        \\  ✓ Type Checking                                40ms, RSS 12MB - 46MB
        \\  ✓ Shared Lowering + Compile-Time Eval          76ms, RSS 37MB - 44MB
        \\  ✓ Specializing                                  4ms, RSS 44MB - 45MB
        \\  ✓ Static Data                                   1ms, RSS 44MB
        \\  ✓ LLVM IR Generation                            3ms, RSS 44MB
        \\  ✓ LLVM Optimize + Emit                         84ms, RSS 44MB - 57MB
        \\  ✓ Linking                                      10ms, RSS 57MB - 69MB
    ;
    const t = parseRocTimings(sample, 220.0);
    try testing.expectApproxEqAbs(@as(f64, 118.0), t.frontend_ms, 0.01);
    try testing.expectApproxEqAbs(@as(f64, 102.0), t.codegen_ms, 0.01);
}

test "parseRocTimings reads grouped digits and skips breakdown rows" {
    const testing = std.testing;
    const sample =
        \\roc build                                       10.7s, peak RSS 846MB
        \\  ✓ Resolving Dependencies                        3ms, RSS 7MB - 8MB
        \\  ✓ Type Checking                                46ms, RSS 8MB - 846MB
        \\      Parsing (summed)                            4ms
        \\  ✓ Checked Publication Detail                   48ms
        \\  ✓ Shared Lowering + Compile-Time Eval       4_769ms, RSS 36MB - 138MB
        \\      Static Data                                 0ms
        \\  ✓ Shared Monotype Lowering Detail              38ms, RSS 36MB - 138MB
        \\  ✓ Specializing                                190ms, RSS 138MB - 246MB
        \\  ✓ LIR Pass Phases                             117ms
        \\  ✓ LIR Pass Steps                              117ms
        \\  ✓ Static Data                                   0ms, RSS 156MB
        \\  ✓ LLVM IR Generation                           46ms, RSS 156MB - 163MB
        \\  ✓ LLVM Optimize + Emit                      5_655ms, RSS 158MB - 295MB
        \\  ✓ Linking                                      14ms, RSS 203MB - 209MB
        \\  Slowest Module Check and Publication
    ;
    const t = parseRocTimings(sample, 10700.0);
    try testing.expectApproxEqAbs(@as(f64, 4818.0), t.frontend_ms, 0.01);
    try testing.expectApproxEqAbs(@as(f64, 5905.0), t.codegen_ms, 0.01);
}

test "parseRocTimings counts the native backend's phases as codegen" {
    const testing = std.testing;
    const sample =
        \\  ✓ Resolving Dependencies                        0ms, RSS 7MB - 8MB
        \\  ✓ Type Checking                                26ms, RSS 8MB - 849MB
        \\  ✓ Shared Lowering + Compile-Time Eval       5_025ms, RSS 35MB - 138MB
        \\  ✓ Specializing                                480ms, RSS 137MB - 254MB
        \\  ✓ Post-ARC Steps                                3ms
        \\  ✓ Static Data                                   0ms, RSS 137MB
        \\  ✓ arm64 Backend                                44ms, RSS 137MB - 152MB
        \\  ✓ Object Materialization                        1ms, RSS 151MB
        \\  ✓ Preparing Link Inputs                         1ms, RSS 151MB
        \\  ✓ Linking                                       9ms, RSS 151MB
    ;
    const t = parseRocTimings(sample, 5600.0);
    try testing.expectApproxEqAbs(@as(f64, 5051.0), t.frontend_ms, 0.01);
    try testing.expectApproxEqAbs(@as(f64, 535.0), t.codegen_ms, 0.01);
}

test "parseMsFromLine ignores an ms inside the row name and parses decimals" {
    const testing = std.testing;
    try testing.expectApproxEqAbs(@as(f64, 1234567.0), parseMsFromLine("  ✓ Platforms  1_234_567ms").?, 0.01);
    try testing.expectApproxEqAbs(@as(f64, 0.5), parseMsFromLine("  ✓ Small  0.5ms").?, 0.001);
    try testing.expectApproxEqAbs(@as(f64, 1234.5), parseMsFromLine("  ✓ Mid  1_234.5ms").?, 0.001);
    try testing.expect(parseMsFromLine("  Frontend checking work") == null);
}

test "LogRatios gives the mean and its standard error" {
    const testing = std.testing;
    var r: LogRatios = .{};
    try testing.expectEqual(@as(f64, 0.0), r.stdErr());
    r.add(0.1);
    try testing.expectEqual(@as(f64, 0.0), r.stdErr());
    try testing.expectEqual(@as(f64, 0.0), r.interval95());
    r.add(0.3);
    r.add(0.2);
    try testing.expectApproxEqAbs(@as(f64, 0.2), r.mean(), 1e-12);
    // Sample standard deviation 0.1 over three pairs, so two degrees of freedom.
    const se = 0.1 / @sqrt(3.0);
    try testing.expectApproxEqAbs(se, r.stdErr(), 1e-12);
    try testing.expectApproxEqAbs(4.303 * se, r.interval95(), 1e-12);
    try testing.expectApproxEqAbs(4.303 * se / normal_975, r.widenedStdErr(), 1e-12);
    // Many pairs need no widening.
    var many: LogRatios = .{};
    for (0..100) |i| many.add(if (i % 2 == 0) 0.1 else -0.1);
    try testing.expectApproxEqAbs(many.stdErr(), many.widenedStdErr(), 1e-12);
}

test "isOptLevel accepts the levels that build an executable" {
    const testing = std.testing;
    try testing.expect(isOptLevel("native"));
    try testing.expect(isOptLevel(default_opt));
    try testing.expect(!isOptLevel("interpreter"));
    try testing.expect(!isOptLevel("fast"));
}

test "compareOutputs handles exact and explicit float tolerance" {
    const testing = std.testing;
    try testing.expectEqual(OutputMatch.exact, compareOutputs("collatz=123\n", "collatz=123", 0.0));
    try testing.expectEqual(OutputMatch.diff, compareOutputs("nbody=-169075.1638", "nbody=-169075.1639", 0.0));
    try testing.expectEqual(OutputMatch.tol, compareOutputs("nbody=-169075.1638", "nbody=-169075.1639", 1e-6));
    try testing.expectEqual(OutputMatch.diff, compareOutputs("nbody=-169075.1638", "nbody=-170000.0", 1e-6));
}

test "inspectCodeSectionBytes parses Mach-O 64-bit __TEXT,__text and hashes static data sections" {
    const testing = std.testing;
    const hdr_sz = @sizeOf(std.macho.mach_header_64);
    const seg_sz = @sizeOf(std.macho.segment_command_64);
    const sect_sz = @sizeOf(std.macho.section_64);
    const code_off: usize = hdr_sz + seg_sz + 2 * sect_sz;
    const payload = [_]u8{ 0xD6, 0x5F, 0x03, 0xC0, 0x1F, 0x20, 0x03, 0xD5 };
    const rodata1 = [_]u8{ 1, 2, 3, 4 };
    const rodata2 = [_]u8{ 1, 2, 3, 9 };

    var buf: [code_off + payload.len + rodata1.len]u8 = @splat(0);
    var hdr: std.macho.mach_header_64 = .{ .ncmds = 1, .sizeofcmds = seg_sz + 2 * sect_sz };
    @memcpy(buf[0..hdr_sz], std.mem.asBytes(&hdr));

    var seg: std.macho.segment_command_64 = .{
        .cmd = .SEGMENT_64,
        .cmdsize = seg_sz + 2 * sect_sz,
        .segname = @splat(0),
        .nsects = 2,
    };
    @memcpy(seg.segname[0..6], "__TEXT");
    @memcpy(buf[hdr_sz .. hdr_sz + seg_sz], std.mem.asBytes(&seg));

    var sect1: std.macho.section_64 = .{
        .sectname = @splat(0),
        .segname = @splat(0),
        .size = payload.len,
        .offset = @intCast(code_off),
    };
    @memcpy(sect1.sectname[0..6], "__text");
    @memcpy(sect1.segname[0..6], "__TEXT");
    @memcpy(buf[hdr_sz + seg_sz .. hdr_sz + seg_sz + sect_sz], std.mem.asBytes(&sect1));

    var sect2: std.macho.section_64 = .{
        .sectname = @splat(0),
        .segname = @splat(0),
        .size = rodata1.len,
        .offset = @intCast(code_off + payload.len),
    };
    @memcpy(sect2.sectname[0..7], "__const");
    @memcpy(sect2.segname[0..6], "__TEXT");
    @memcpy(buf[hdr_sz + seg_sz + sect_sz .. code_off], std.mem.asBytes(&sect2));
    @memcpy(buf[code_off .. code_off + payload.len], &payload);
    @memcpy(buf[code_off + payload.len ..], &rodata1);

    const info1 = try inspectCodeSectionBytes(&buf);
    try testing.expectEqual(@as(u64, payload.len), info1.text_bytes);

    @memcpy(buf[code_off + payload.len ..], &rodata2);
    const info2 = try inspectCodeSectionBytes(&buf);
    try testing.expectEqual(@as(u64, payload.len), info2.text_bytes);
    try testing.expect(!std.mem.eql(u8, &info1.code_blake3, &info2.code_blake3));
}

test "classifyChangedCompilerPaths distinguishes monotone IR passes from hardware-boundary layers" {
    const testing = std.testing;
    try testing.expectEqualStrings("monotone", classifyChangedCompilerPaths("src/lir/arc.zig\nsrc/lir/range_prove.zig\n"));
    try testing.expectEqualStrings("boundary", classifyChangedCompilerPaths("src/lir/arc.zig\nsrc/backend/llvm/Builder.zig\n"));
    try testing.expectEqualStrings("boundary", classifyChangedCompilerPaths("src/lir/inline_plan.zig\n"));
    try testing.expectEqualStrings("auto", classifyChangedCompilerPaths("README.md\n"));
}

test "parseTimeAndHwStderr parses macOS time -l, Linux perf stat, and ROC_ALLOC_STATS" {
    const testing = std.testing;
    const mac_stderr =
        \\ROC_ALLOC_STATS|4201|819200
        \\        0.12 real         0.11 user         0.01 sys
        \\             4194304  maximum resident set size
        \\           512345678  instructions retired
        \\           256111222  cycles elapsed
    ;
    const ms = parseTimeAndHwStderr(mac_stderr);
    try testing.expectEqual(@as(u64, 4201), ms.alloc_count);
    try testing.expectEqual(@as(u64, 819200), ms.alloc_bytes);
    try testing.expectEqual(@as(u64, 4194304), ms.rss_bytes);
    try testing.expectEqual(@as(u64, 512345678), ms.instructions);
    try testing.expectEqual(@as(u64, 256111222), ms.cycles);

    const linux_stderr =
        \\ROC_ALLOC_STATS|100|4096
        \\987654321||instructions:u|1200000|100.00
        \\444333222||cycles:u|1200000|100.00
        \\12345||branch-misses:u|1200000|100.00
        \\    Maximum resident set size (kbytes): 8192
    ;
    const ls = parseTimeAndHwStderr(linux_stderr);
    try testing.expectEqual(@as(u64, 100), ls.alloc_count);
    try testing.expectEqual(@as(u64, 4096), ls.alloc_bytes);
    try testing.expectEqual(@as(u64, 8192 * 1024), ls.rss_bytes);
    try testing.expectEqual(@as(u64, 987654321), ls.instructions);
    try testing.expectEqual(@as(u64, 444333222), ls.cycles);
    try testing.expectEqual(@as(u64, 12345), ls.branch_misses);
}
