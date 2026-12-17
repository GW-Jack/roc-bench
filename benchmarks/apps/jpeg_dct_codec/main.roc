app [run!] { pf: platform "../../platform/main.roc" }

import Bitstream
import Dct
import Entropy

## End-to-end 8x8 DCT block image codec (Forward DCT -> Quantization -> Zigzag ->
## DC/AC RLE Entropy Bitstream -> Decode -> Dequant -> Inverse IDCT).
## Whole-program media-codec benchmark inspired by llvm-test-suite Mediabench/JM/ALAC.

make_block : U64, U64, U64 -> List(I32)
make_block = |bx, by, extra| {
	var $blk = List.with_capacity(64)
	var $y = 0.U64
	while $y < 8 {
		var $x = 0.U64
		while $x < 8 {
			gx = bx * 8 + $x
			gy = by * 8 + $y
			# Smooth gradient + deterministic texture pattern in [-128..127]
			v = ((gx * 3 + gy * 5 + (gx.bitwise_xor(gy)) * 2 + extra * 7) % 256).to_i32_wrap() - 128
			$blk = List.append($blk, v)
			$x = $x + 1
		}
		$y = $y + 1
	}
	$blk
}

run! : Str => Str
run! = |input| {
	extra = Str.count_utf8_bytes(input)
	bw = 48.U64
	bh = 240.U64 + extra * 5
	total_blocks = bw * bh

	# Encode full image into a bit-packed stream
	var $writer = Bitstream.writer_new(total_blocks * 32)
	var $prev_dc = 0.I32
	var $orig_blocks = List.with_capacity(total_blocks)

	var $by = 0.U64
	while $by < bh {
		var $bx = 0.U64
		while $bx < bw {
			blk = make_block($bx, $by, extra)
			$orig_blocks = List.append($orig_blocks, blk)
			zz = Dct.fdct_quant_zigzag(blk)
			(w_next, dc_next) = Entropy.encode_block($writer, zz, $prev_dc)
			$writer = w_next
			$prev_dc = dc_next
			$bx = $bx + 1
		}
		$by = $by + 1
	}
	stream = Bitstream.writer_finish($writer)
	stream_len = List.len(stream)

	# Decode full bitstream back through inverse IDCT and compute SAD error + bitstream hash
	var $reader = Bitstream.reader_new(stream)
	var $dec_dc = 0.I32
	var $sad = 0.U64
	var $b = 0.U64
	while $b < total_blocks {
		(zz_dec, dc_next, r_next) = Entropy.decode_block($reader, $dec_dc)
		$dec_dc = dc_next
		$reader = r_next
		recon = Dct.dequant_idct(zz_dec)
		orig = List.get($orig_blocks, $b) ?? []
		var $k = 0.U64
		while $k < 64 {
			d = (List.get(orig, $k) ?? 0) - (List.get(recon, $k) ?? 0)
			ad = if d < 0 { (0 - d).to_u64_wrap() } else { d.to_u64_wrap() }
			$sad = $sad + ad
			$k = $k + 1
		}
		$b = $b + 1
	}

	var $shash = 1469598103934665603.U64
	var $i = 0.U64
	while $i < stream_len {
		byte = List.get(stream, $i) ?? 0
		$shash = $shash.bitwise_xor(byte.to_u64()).times_wrap(1099511628211)
		$i = $i + 1
	}

	"jpeg_dct_codec=${total_blocks.to_str()}:${stream_len.to_str()}:${$sad.to_str()}:${$shash.to_str()}"
}
