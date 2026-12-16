{ SPDX-License-Identifier: 0BSD OR CC0-1.0 OR Unlicense }
unit ppng;
{** Single file PNG loader, inspired by stb_image.h.
  Decodes the PNG baseline (all colour types, bit depths 1..16, every scanline
  filter, and Adam7 interlacing) to a flat 8-bit-per-channel pixel buffer. The
  API is flat and returns nil on failure rather than raising; a per-thread
  reason string explains the last failure. See README.md for the contract. }

{$mode objfpc}{$H+}

interface

{ Load a PNG from a file. On success returns width*height*channels bytes (row
  major, top to bottom, 8 bits per channel) and sets width, height, and the
  file's native channel count. desiredChannels forces the output channel count
  (0 keeps the native count; 1..4 request grey, grey+alpha, rgb, rgba). Returns
  nil on failure; see PpngFailureReason. Free the result with PpngFree. }
function PpngLoad(const fileName: String;
  out width, height, channels: LongInt;
  desiredChannels: LongInt): PByte;

{ Load a PNG from a memory buffer that holds the whole file. }
function PpngLoadFromMemory(data: PByte; len: LongInt;
  out width, height, channels: LongInt;
  desiredChannels: LongInt): PByte;

{ As PpngLoad and PpngLoadFromMemory, but return 16 bits per channel in host
  byte order. The buffer holds width*height*channels Word values. 8-bit and
  smaller samples are expanded to the full 16-bit range; alpha the file lacks is
  filled with 65535. Free the result with PpngFree16. }
function PpngLoad16(const fileName: String;
  out width, height, channels: LongInt;
  desiredChannels: LongInt): PWord;

function PpngLoadFromMemory16(data: PByte; len: LongInt;
  out width, height, channels: LongInt;
  desiredChannels: LongInt): PWord;

{ Report width, height, and native channel count without decoding pixels. }
function PpngInfo(const fileName: String;
  out width, height, channels: LongInt): Boolean;
function PpngInfoFromMemory(data: PByte; len: LongInt;
  out width, height, channels: LongInt): Boolean;

{ Set per-thread size limits for later PpngLoad and PpngLoadFromMemory calls.
  A value of 0, the default, means no limit for that field. maxPixels caps
  width*height. Use this to reject oversized untrusted input cheaply: an
  over-limit image fails before any pixel buffer is allocated, so a tiny file
  that claims huge dimensions cannot force a large allocation. PpngInfo is not
  affected, so you can still read a rejected image's dimensions. }
procedure PpngSetLimits(maxWidth, maxHeight, maxPixels: LongInt);

{ Flip the decoded image vertically, so the first output row is the bottom row
  of the image. Off by default. The setting is per-thread and applies to later
  PpngLoad, PpngLoadFromMemory, and the 16-bit loaders. Useful for APIs such as
  OpenGL whose textures start at the bottom-left. PpngInfo is not affected. }
procedure PpngSetFlipVertically(flip: Boolean);

{ Premultiply each colour channel by its alpha when the output has an alpha
  channel (2 or 4 channels). Off by default. The setting is per-thread and
  applies to later PpngLoad, PpngLoadFromMemory, and the 16-bit loaders. Output
  with no alpha channel (1 or 3 channels) is unaffected. }
procedure PpngSetPremultiplyAlpha(premultiply: Boolean);

{ Free a buffer returned by PpngLoad or PpngLoadFromMemory. nil is allowed. }
procedure PpngFree(pixels: PByte);

{ Free a buffer returned by PpngLoad16 or PpngLoadFromMemory16. nil is allowed. }
procedure PpngFree16(pixels: PWord);

{ The reason for the most recent failure on the calling thread. }
function PpngFailureReason: String;

implementation

uses SysUtils;

{ ---- Constants ---- }

const
  { DEFLATE length codes 257..285: base value and extra bits. }
  LenBase: array[0..28] of LongInt = (
    3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59,
    67, 83, 99, 115, 131, 163, 195, 227, 258);
  LenExtra: array[0..28] of LongInt = (
    0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3,
    4, 4, 4, 4, 5, 5, 5, 5, 0);
  { DEFLATE distance codes 0..29: base value and extra bits. }
  DistBase: array[0..29] of LongInt = (
    1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513,
    769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577);
  DistExtra: array[0..29] of LongInt = (
    0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8,
    9, 9, 10, 10, 11, 11, 12, 12, 13, 13);
  { Order in which code-length code lengths appear in a dynamic block. }
  ClcOrder: array[0..18] of LongInt = (
    16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15);
  { Adam7 interlace pass origins and strides. }
  AdamX: array[0..6] of LongInt = (0, 4, 0, 2, 0, 1, 0);
  AdamY: array[0..6] of LongInt = (0, 0, 4, 0, 2, 0, 1);
  AdamSX: array[0..6] of LongInt = (8, 8, 4, 4, 2, 2, 1);
  AdamSY: array[0..6] of LongInt = (8, 8, 8, 4, 4, 2, 2);

  PngSig: array[0..7] of Byte = (137, 80, 78, 71, 13, 10, 26, 10);

{ ---- Types ---- }

type
  EPpng = class(Exception);

  THuff = record
    count: array[0..15] of LongInt;
    symbol: array[0..319] of LongInt;
  end;

  TPng = record
    { Input (whole PNG file). }
    input: PByte;
    inputLen: LongInt;
    { Image header. }
    width, height: LongInt;
    bitDepth, colorType, interlace: LongInt;
    compCount: LongInt;   { samples per pixel in the IDAT stream }
    nativeComp: LongInt;  { expanded channel count the loader reports }
    { Palette and transparency. }
    palR, palG, palB: array[0..255] of Byte;
    palCount: LongInt;
    trns: array[0..255] of Byte;
    trnsCount: LongInt;
    hasTrns: Boolean;
    { Colour-key transparency for greyscale and truecolour (tRNS). The key is
      held at the image's native sample precision. }
    hasColorKey: Boolean;
    keyR, keyG, keyB: LongWord;
    { Compressed-stream bit reader (DEFLATE). }
    src: PByte;
    srcPos, srcEnd: LongInt;
    bitbuf: LongWord;
    bitcnt: LongInt;
    { Huffman tables for the block being decoded. }
    lencode, distcode: THuff;
  end;

{ ---- Globals ---- }

threadvar
  gReason: String;
  gMaxWidth, gMaxHeight, gMaxPixels: LongInt;  { 0 = no limit }
  gFlipVertical: Boolean;
  gPremultiply: Boolean;

var
  crcTable: array[0..255] of LongWord;

{ ---- Error helper ---- }

procedure Die(const msg: String);
begin
  raise EPpng.Create(msg);
end;

{ ---- Big-endian and CRC helpers ---- }

function Be32(p: PByte; off: LongInt): LongWord;
begin
  Be32 := (LongWord(p[off]) shl 24) or (LongWord(p[off + 1]) shl 16)
       or (LongWord(p[off + 2]) shl 8) or LongWord(p[off + 3]);
end;

procedure InitCrcTable;
var
  n, k: LongInt;
  c: LongWord;
begin
  for n := 0 to 255 do begin
    c := LongWord(n);
    for k := 0 to 7 do
      if (c and 1) <> 0 then
        c := $EDB88320 xor (c shr 1)
      else
        c := c shr 1;
    crcTable[n] := c;
  end;
end;

{ CRC32 over input[off .. off+len-1]. }
function Crc32(p: PByte; off, len: LongInt): LongWord;
var
  c: LongWord;
  i: LongInt;
begin
  c := $FFFFFFFF;
  for i := 0 to len - 1 do
    c := crcTable[(c xor p[off + i]) and $FF] xor (c shr 8);
  Crc32 := c xor $FFFFFFFF;
end;

function Adler32(p: PByte; len: LongInt): LongWord;
var
  a, b: LongWord;
  i: LongInt;
begin
  a := 1; b := 0;
  for i := 0 to len - 1 do begin
    a := (a + p[i]) mod 65521;
    b := (b + a) mod 65521;
  end;
  Adler32 := (b shl 16) or a;
end;

{ ---- DEFLATE bit reader ---- }

function GetBits(var ctx: TPng; need: LongInt): LongWord;
begin
  while ctx.bitcnt < need do begin
    if ctx.srcPos >= ctx.srcEnd then Die('deflate: unexpected end of data');
    ctx.bitbuf := ctx.bitbuf or (LongWord(ctx.src[ctx.srcPos]) shl ctx.bitcnt);
    Inc(ctx.srcPos);
    Inc(ctx.bitcnt, 8);
  end;
  GetBits := ctx.bitbuf and ((LongWord(1) shl need) - 1);
  ctx.bitbuf := ctx.bitbuf shr need;
  Dec(ctx.bitcnt, need);
end;

{ ---- Huffman (canonical, after Mark Adler's puff.c) ---- }

function HuffConstruct(var h: THuff; const lengths: array of LongInt;
  n: LongInt): LongInt;
var
  len, sym, left: LongInt;
  offs: array[0..15] of LongInt;
begin
  for len := 0 to 15 do h.count[len] := 0;
  for sym := 0 to n - 1 do Inc(h.count[lengths[sym]]);
  if h.count[0] = n then exit(0);
  left := 1;
  for len := 1 to 15 do begin
    left := left shl 1;
    left := left - h.count[len];
    if left < 0 then exit(left);
  end;
  offs[1] := 0;
  for len := 1 to 14 do offs[len + 1] := offs[len] + h.count[len];
  for sym := 0 to n - 1 do
    if lengths[sym] <> 0 then begin
      h.symbol[offs[lengths[sym]]] := sym;
      Inc(offs[lengths[sym]]);
    end;
  HuffConstruct := left;
end;

function HuffDecode(var ctx: TPng; const h: THuff): LongInt;
var
  len, code, first, index, count: LongInt;
begin
  code := 0; first := 0; index := 0;
  for len := 1 to 15 do begin
    code := code or LongInt(GetBits(ctx, 1));
    count := h.count[len];
    if code - count < first then exit(h.symbol[index + (code - first)]);
    index := index + count;
    first := (first + count) shl 1;
    code := code shl 1;
  end;
  Die('deflate: invalid huffman code');
  HuffDecode := -1;
end;

{ ---- DEFLATE block decoding ---- }

{ Decode one block body into dst using ctx.lencode / ctx.distcode. }
procedure InflateCodes(var ctx: TPng; dst: PByte; var dstPos: LongInt;
  dstCap: LongInt);
var
  sym, dsym, length, dist, k: LongInt;
begin
  while True do begin
    sym := HuffDecode(ctx, ctx.lencode);
    if sym < 256 then begin
      if dstPos >= dstCap then Die('deflate: output overrun');
      dst[dstPos] := Byte(sym);
      Inc(dstPos);
    end else if sym = 256 then
      break
    else begin
      sym := sym - 257;
      if sym >= 29 then Die('deflate: invalid length code');
      length := LenBase[sym] + LongInt(GetBits(ctx, LenExtra[sym]));
      dsym := HuffDecode(ctx, ctx.distcode);
      if dsym >= 30 then Die('deflate: invalid distance code');
      dist := DistBase[dsym] + LongInt(GetBits(ctx, DistExtra[dsym]));
      if dist > dstPos then Die('deflate: distance too far back');
      if dstPos + length > dstCap then Die('deflate: output overrun');
      for k := 0 to length - 1 do begin
        dst[dstPos] := dst[dstPos - dist];
        Inc(dstPos);
      end;
    end;
  end;
end;

procedure InflateFixed(var ctx: TPng; dst: PByte; var dstPos: LongInt;
  dstCap: LongInt);
var
  lengths: array[0..287] of LongInt;
  i: LongInt;
begin
  for i := 0 to 143 do lengths[i] := 8;
  for i := 144 to 255 do lengths[i] := 9;
  for i := 256 to 279 do lengths[i] := 7;
  for i := 280 to 287 do lengths[i] := 8;
  HuffConstruct(ctx.lencode, lengths, 288);
  for i := 0 to 29 do lengths[i] := 5;
  HuffConstruct(ctx.distcode, lengths, 30);
  InflateCodes(ctx, dst, dstPos, dstCap);
end;

procedure InflateDynamic(var ctx: TPng; dst: PByte; var dstPos: LongInt;
  dstCap: LongInt);
var
  nlen, ndist, ncode, index, sym, len, repeatN, err, i: LongInt;
  codeLengths: array[0..18] of LongInt;
  lengths: array[0..319] of LongInt;
  distLengths: array[0..29] of LongInt;
begin
  nlen := LongInt(GetBits(ctx, 5)) + 257;
  ndist := LongInt(GetBits(ctx, 5)) + 1;
  ncode := LongInt(GetBits(ctx, 4)) + 4;
  if (nlen > 286) or (ndist > 30) then Die('deflate: bad code counts');

  for i := 0 to 18 do codeLengths[i] := 0;
  for i := 0 to ncode - 1 do
    codeLengths[ClcOrder[i]] := LongInt(GetBits(ctx, 3));
  if HuffConstruct(ctx.lencode, codeLengths, 19) <> 0 then
    Die('deflate: bad code-length code');

  index := 0;
  while index < nlen + ndist do begin
    sym := HuffDecode(ctx, ctx.lencode);
    if sym < 16 then begin
      lengths[index] := sym;
      Inc(index);
    end else begin
      len := 0;
      if sym = 16 then begin
        if index = 0 then Die('deflate: repeat with no previous length');
        len := lengths[index - 1];
        repeatN := 3 + LongInt(GetBits(ctx, 2));
      end else if sym = 17 then
        repeatN := 3 + LongInt(GetBits(ctx, 3))
      else
        repeatN := 11 + LongInt(GetBits(ctx, 7));
      if index + repeatN > nlen + ndist then Die('deflate: too many lengths');
      while repeatN > 0 do begin
        lengths[index] := len;
        Inc(index);
        Dec(repeatN);
      end;
    end;
  end;
  if lengths[256] = 0 then Die('deflate: no end-of-block code');

  err := HuffConstruct(ctx.lencode, lengths, nlen);
  if (err <> 0) and ((err < 0)
    or (nlen <> ctx.lencode.count[0] + ctx.lencode.count[1])) then
    Die('deflate: incomplete literal/length code');

  for i := 0 to ndist - 1 do distLengths[i] := lengths[nlen + i];
  err := HuffConstruct(ctx.distcode, distLengths, ndist);
  if (err <> 0) and ((err < 0)
    or (ndist <> ctx.distcode.count[0] + ctx.distcode.count[1])) then
    Die('deflate: incomplete distance code');

  InflateCodes(ctx, dst, dstPos, dstCap);
end;

{ Inflate a zlib stream (ctx.src .. ctx.srcEnd) into dst, verify the adler32,
  and return the number of bytes produced. }
function Inflate(var ctx: TPng; dst: PByte; dstCap: LongInt): LongInt;
var
  cmf, flg: LongInt;
  bfinal, btype, blen, nlen: LongInt;
  dstPos: LongInt;
  adlerStored, adlerCalc: LongWord;
begin
  if ctx.srcEnd < 2 then Die('zlib: stream too short');
  cmf := ctx.src[0];
  flg := ctx.src[1];
  if (cmf and 15) <> 8 then Die('zlib: unsupported compression method');
  if (cmf shr 4) > 7 then Die('zlib: invalid window size');
  if ((cmf * 256 + flg) mod 31) <> 0 then Die('zlib: bad header check');
  if (flg and 32) <> 0 then Die('zlib: preset dictionary not supported');
  ctx.srcPos := 2;
  ctx.bitbuf := 0;
  ctx.bitcnt := 0;
  dstPos := 0;

  repeat
    bfinal := LongInt(GetBits(ctx, 1));
    btype := LongInt(GetBits(ctx, 2));
    case btype of
      0: begin
        { Stored block: align to the next byte boundary. }
        ctx.bitbuf := 0;
        ctx.bitcnt := 0;
        if ctx.srcPos + 4 > ctx.srcEnd then Die('deflate: truncated stored block');
        blen := ctx.src[ctx.srcPos] or (ctx.src[ctx.srcPos + 1] shl 8);
        nlen := ctx.src[ctx.srcPos + 2] or (ctx.src[ctx.srcPos + 3] shl 8);
        Inc(ctx.srcPos, 4);
        if blen <> ((not nlen) and $FFFF) then
          Die('deflate: bad stored length');
        if ctx.srcPos + blen > ctx.srcEnd then
          Die('deflate: truncated stored data');
        if dstPos + blen > dstCap then Die('deflate: output overrun');
        if blen > 0 then
          Move((ctx.src + ctx.srcPos)^, (dst + dstPos)^, blen);
        Inc(ctx.srcPos, blen);
        Inc(dstPos, blen);
      end;
      1: InflateFixed(ctx, dst, dstPos, dstCap);
      2: InflateDynamic(ctx, dst, dstPos, dstCap);
    else
      Die('deflate: invalid block type');
    end;
  until bfinal = 1;

  { The adler32 trailer follows on the next byte boundary. }
  ctx.bitbuf := 0;
  ctx.bitcnt := 0;
  if ctx.srcPos + 4 > ctx.srcEnd then Die('zlib: missing adler32 checksum');
  adlerStored := Be32(ctx.src, ctx.srcPos);
  adlerCalc := Adler32(dst, dstPos);
  if adlerStored <> adlerCalc then Die('zlib: bad adler32 checksum');

  Inflate := dstPos;
end;

{ ---- PNG chunk parsing ---- }

function ColorComponents(colorType: LongInt): LongInt;
begin
  case colorType of
    0: ColorComponents := 1;
    2: ColorComponents := 3;
    3: ColorComponents := 1;
    4: ColorComponents := 2;
    6: ColorComponents := 4;
  else
    ColorComponents := 0;
  end;
end;

procedure ValidateHeader(var ctx: TPng);
var
  ok: Boolean;
begin
  if (ctx.width <= 0) or (ctx.height <= 0) then Die('bad image dimensions');
  ok := False;
  case ctx.colorType of
    0: ok := ctx.bitDepth in [1, 2, 4, 8, 16];
    2, 4, 6: ok := ctx.bitDepth in [8, 16];
    3: ok := ctx.bitDepth in [1, 2, 4, 8];
  else
    Die('unsupported colour type');
  end;
  if not ok then Die('invalid bit depth for colour type');
  if ctx.interlace > 1 then Die('unsupported interlace method');
  ctx.compCount := ColorComponents(ctx.colorType);
end;

{ Parse chunks. When wantPixels is true, concatenate all IDAT data into idat
  and stop at IEND; otherwise stop at the first IDAT (enough for metadata). }
procedure ParseChunks(var ctx: TPng; wantPixels: Boolean;
  var idat: PByte; var idatLen: LongInt);
var
  pos, clen, dataOff, crcOff: LongInt;
  crcStored: LongWord;
  haveIhdr, done: Boolean;
  idatCap: LongInt;

  function TypeIs(off: LongInt; const t: String): Boolean;
  begin
    TypeIs := (ctx.input[off] = Ord(t[1])) and (ctx.input[off + 1] = Ord(t[2]))
      and (ctx.input[off + 2] = Ord(t[3])) and (ctx.input[off + 3] = Ord(t[4]));
  end;

  procedure AppendIdat(off, n: LongInt);
  var
    need: LongInt;
    p: PByte;
  begin
    need := idatLen + n;
    if need > idatCap then begin
      if idatCap = 0 then idatCap := 8192;
      while idatCap < need do idatCap := idatCap * 2;
      p := GetMem(idatCap);
      if idat <> nil then begin
        if idatLen > 0 then Move(idat^, p^, idatLen);
        FreeMem(idat);
      end;
      idat := p;
    end;
    Move((ctx.input + off)^, (idat + idatLen)^, n);
    idatLen := need;
  end;

var
  i: LongInt;
begin
  idat := nil;
  idatLen := 0;
  idatCap := 0;
  haveIhdr := False;
  done := False;

  if ctx.inputLen < 8 then Die('not a PNG file');
  for i := 0 to 7 do
    if ctx.input[i] <> PngSig[i] then Die('not a PNG file');

  pos := 8;
  while not done do begin
    if pos + 8 > ctx.inputLen then Die('truncated chunk header');
    clen := LongInt(Be32(ctx.input, pos));
    if clen < 0 then Die('chunk too large');
    dataOff := pos + 8;
    if Int64(dataOff) + clen + 4 > ctx.inputLen then Die('truncated chunk');
    crcOff := dataOff + clen;
    crcStored := Be32(ctx.input, crcOff);
    if Crc32(ctx.input, pos + 4, 4 + clen) <> crcStored then
      Die('chunk CRC mismatch');

    if TypeIs(pos + 4, 'IHDR') then begin
      if clen <> 13 then Die('bad IHDR length');
      ctx.width := LongInt(Be32(ctx.input, dataOff));
      ctx.height := LongInt(Be32(ctx.input, dataOff + 4));
      ctx.bitDepth := ctx.input[dataOff + 8];
      ctx.colorType := ctx.input[dataOff + 9];
      if ctx.input[dataOff + 10] <> 0 then Die('unsupported compression method');
      if ctx.input[dataOff + 11] <> 0 then Die('unsupported filter method');
      ctx.interlace := ctx.input[dataOff + 12];
      ValidateHeader(ctx);
      haveIhdr := True;
    end else if TypeIs(pos + 4, 'PLTE') then begin
      if not haveIhdr then Die('PLTE before IHDR');
      if (clen mod 3) <> 0 then Die('bad PLTE length');
      ctx.palCount := clen div 3;
      if ctx.palCount > 256 then Die('palette too large');
      for i := 0 to ctx.palCount - 1 do begin
        ctx.palR[i] := ctx.input[dataOff + i * 3];
        ctx.palG[i] := ctx.input[dataOff + i * 3 + 1];
        ctx.palB[i] := ctx.input[dataOff + i * 3 + 2];
      end;
    end else if TypeIs(pos + 4, 'tRNS') then begin
      case ctx.colorType of
        0: begin
          if clen < 2 then Die('bad tRNS length');
          ctx.keyR := (LongWord(ctx.input[dataOff]) shl 8) or ctx.input[dataOff + 1];
          ctx.hasColorKey := True;
        end;
        2: begin
          if clen < 6 then Die('bad tRNS length');
          ctx.keyR := (LongWord(ctx.input[dataOff]) shl 8) or ctx.input[dataOff + 1];
          ctx.keyG := (LongWord(ctx.input[dataOff + 2]) shl 8) or ctx.input[dataOff + 3];
          ctx.keyB := (LongWord(ctx.input[dataOff + 4]) shl 8) or ctx.input[dataOff + 5];
          ctx.hasColorKey := True;
        end;
        3: begin
          if clen > 256 then Die('bad tRNS length');
          ctx.trnsCount := clen;
          for i := 0 to clen - 1 do ctx.trns[i] := ctx.input[dataOff + i];
          ctx.hasTrns := True;
        end;
      end;
    end else if TypeIs(pos + 4, 'IDAT') then begin
      if not haveIhdr then Die('IDAT before IHDR');
      if not wantPixels then begin
        done := True;
        pos := crcOff + 4;
        continue;
      end;
      AppendIdat(dataOff, clen);
    end else if TypeIs(pos + 4, 'IEND') then
      done := True;

    pos := crcOff + 4;
  end;

  if not haveIhdr then Die('missing IHDR');
  if (ctx.colorType = 3) and (ctx.palCount = 0) then Die('palette image has no PLTE');

  { Decide the reported channel count now that tRNS is known. }
  case ctx.colorType of
    0: if ctx.hasColorKey then ctx.nativeComp := 2 else ctx.nativeComp := 1;
    2: if ctx.hasColorKey then ctx.nativeComp := 4 else ctx.nativeComp := 3;
    3: if ctx.hasTrns then ctx.nativeComp := 4 else ctx.nativeComp := 3;
    4: ctx.nativeComp := 2;
    6: ctx.nativeComp := 4;
  end;

  if wantPixels and (idatLen = 0) then Die('no image data');
end;

{ ---- Defiltering and pixel extraction ---- }

function PaethPredictor(a, b, c: LongInt): LongInt;
var
  p, pa, pb, pc: LongInt;
begin
  p := a + b - c;
  pa := Abs(p - a);
  pb := Abs(p - b);
  pc := Abs(p - c);
  if (pa <= pb) and (pa <= pc) then PaethPredictor := a
  else if pb <= pc then PaethPredictor := b
  else PaethPredictor := c;
end;

procedure Unfilter(cur, prev: PByte; count, bpp, filter: LongInt);
var
  i, a, b, c: LongInt;
begin
  for i := 0 to count - 1 do begin
    if i >= bpp then a := cur[i - bpp] else a := 0;
    if prev <> nil then b := prev[i] else b := 0;
    if (prev <> nil) and (i >= bpp) then c := prev[i - bpp] else c := 0;
    case filter of
      0: ;
      1: cur[i] := Byte(cur[i] + a);
      2: cur[i] := Byte(cur[i] + b);
      3: cur[i] := Byte(cur[i] + ((a + b) div 2));
      4: cur[i] := Byte(cur[i] + PaethPredictor(a, b, c));
    else
      Die('unknown scanline filter');
    end;
  end;
end;

{ Read raw sample number idx from a scanline at the image bit depth. }
function GetSample(row: PByte; idx, depth: LongInt): LongWord;
var
  perByte, b, within, shift: LongInt;
begin
  if depth = 16 then
    GetSample := (LongWord(row[idx * 2]) shl 8) or row[idx * 2 + 1]
  else if depth = 8 then
    GetSample := row[idx]
  else begin
    perByte := 8 div depth;
    b := row[idx div perByte];
    within := idx mod perByte;
    shift := 8 - depth * (within + 1);
    GetSample := (LongWord(b) shr shift) and ((LongWord(1) shl depth) - 1);
  end;
end;

{ Expand a sample at the given depth to a full 0..65535 word. The 8-bit output
  path takes the high byte of this, which equals the former direct 8-bit scaling
  for every depth. }
function Scale16(v: LongWord; depth: LongInt): Word;
begin
  case depth of
    16: Scale16 := Word(v);
    8: Scale16 := Word((v shl 8) or v);
    4: Scale16 := Word(v * 4369);
    2: Scale16 := Word(v * 21845);
    1: Scale16 := Word(v * 65535);
  else
    Scale16 := Word(v);
  end;
end;

{ Expand an 8-bit value (palette entry or palette alpha) to 16 bits. }
function Expand8(v: LongWord): Word;
begin
  Expand8 := Word((v shl 8) or v);
end;

{ Defilter one interlace pass from raw[srcPos..] and scatter it into outp. When
  wide, outp is a 16-bit-per-channel buffer; otherwise it is 8-bit and each
  channel is the high byte of the 16-bit value. }
procedure ProcessPass(var ctx: TPng; raw: PByte; var srcPos: LongInt;
  outp: PByte; wide: Boolean;
  passX, passY, stepX, stepY, passW, passH: LongInt);
var
  bytesPerRow, bpp, y, px, imgX, imgY, outIdx, idx, c, nc: LongInt;
  filt: LongInt;
  cur, prev: PByte;
  d: LongInt;
  sampR, sampG, sampB: LongWord;
  comp: array[0..3] of Word;
  pw: PWord;
  pb: PByte;
begin
  if (passW <= 0) or (passH <= 0) then exit;
  d := ctx.bitDepth;
  nc := ctx.nativeComp;
  bytesPerRow := (passW * ctx.compCount * d + 7) div 8;
  bpp := (ctx.compCount * d + 7) div 8;
  if bpp < 1 then bpp := 1;
  prev := nil;

  for y := 0 to passH - 1 do begin
    filt := raw[srcPos];
    Inc(srcPos);
    cur := raw + srcPos;
    Unfilter(cur, prev, bytesPerRow, bpp, filt);

    for px := 0 to passW - 1 do begin
      comp[0] := 0; comp[1] := 0; comp[2] := 0; comp[3] := 0;
      case ctx.colorType of
        0: begin
          sampG := GetSample(cur, px, d);
          comp[0] := Scale16(sampG, d);
          if ctx.hasColorKey then
            if sampG = ctx.keyR then comp[1] := 0 else comp[1] := 65535;
        end;
        2: begin
          sampR := GetSample(cur, px * 3, d);
          sampG := GetSample(cur, px * 3 + 1, d);
          sampB := GetSample(cur, px * 3 + 2, d);
          comp[0] := Scale16(sampR, d);
          comp[1] := Scale16(sampG, d);
          comp[2] := Scale16(sampB, d);
          if ctx.hasColorKey then
            if (sampR = ctx.keyR) and (sampG = ctx.keyG) and (sampB = ctx.keyB) then
              comp[3] := 0
            else
              comp[3] := 65535;
        end;
        3: begin
          idx := LongInt(GetSample(cur, px, d));
          if idx >= ctx.palCount then Die('palette index out of range');
          comp[0] := Expand8(ctx.palR[idx]);
          comp[1] := Expand8(ctx.palG[idx]);
          comp[2] := Expand8(ctx.palB[idx]);
          if ctx.hasTrns then
            if idx < ctx.trnsCount then comp[3] := Expand8(ctx.trns[idx])
            else comp[3] := 65535;
        end;
        4: begin
          comp[0] := Scale16(GetSample(cur, px * 2, d), d);
          comp[1] := Scale16(GetSample(cur, px * 2 + 1, d), d);
        end;
        6: begin
          comp[0] := Scale16(GetSample(cur, px * 4, d), d);
          comp[1] := Scale16(GetSample(cur, px * 4 + 1, d), d);
          comp[2] := Scale16(GetSample(cur, px * 4 + 2, d), d);
          comp[3] := Scale16(GetSample(cur, px * 4 + 3, d), d);
        end;
      end;

      imgX := passX + px * stepX;
      imgY := passY + y * stepY;
      if gFlipVertical then imgY := (ctx.height - 1) - imgY;
      outIdx := (imgY * ctx.width + imgX) * nc;
      if wide then begin
        pw := PWord(outp) + outIdx;
        for c := 0 to nc - 1 do pw[c] := comp[c];
      end else begin
        pb := outp + outIdx;
        for c := 0 to nc - 1 do pb[c] := Byte(comp[c] shr 8);
      end;
    end;

    prev := cur;
    Inc(srcPos, bytesPerRow);
  end;
end;

{ Per-pass sub-image width and height. }
function PassWidth(var ctx: TPng; pass: LongInt): LongInt;
begin
  if ctx.interlace = 0 then exit(ctx.width);
  if ctx.width <= AdamX[pass] then exit(0);
  PassWidth := (ctx.width - AdamX[pass] + AdamSX[pass] - 1) div AdamSX[pass];
end;

function PassHeight(var ctx: TPng; pass: LongInt): LongInt;
begin
  if ctx.interlace = 0 then exit(ctx.height);
  if ctx.height <= AdamY[pass] then exit(0);
  PassHeight := (ctx.height - AdamY[pass] + AdamSY[pass] - 1) div AdamSY[pass];
end;

{ Expected size of the inflated (filtered) raw data. }
function RawSize(var ctx: TPng): Int64;
var
  pass, pw, ph, numPasses, bpr: LongInt;
begin
  RawSize := 0;
  if ctx.interlace = 1 then numPasses := 7 else numPasses := 1;
  for pass := 0 to numPasses - 1 do begin
    pw := PassWidth(ctx, pass);
    ph := PassHeight(ctx, pass);
    if (pw > 0) and (ph > 0) then begin
      bpr := (pw * ctx.compCount * ctx.bitDepth + 7) div 8;
      RawSize := RawSize + Int64(ph) * (1 + bpr);
    end;
  end;
end;

{ ---- Channel conversion ---- }

function LumaByte(r, g, b: Byte): Byte;
begin
  LumaByte := Byte((LongInt(r) * 77 + LongInt(g) * 150 + LongInt(b) * 29) shr 8);
end;

{ Convert a native-channel pixel buffer to desired channels. }
function ConvertChannels(src: PByte; pixels, nativeComp, desired: LongInt): PByte;
var
  i, r, g, b, a: LongInt;
  s, dptr: PByte;
begin
  ConvertChannels := GetMem(pixels * desired);
  dptr := ConvertChannels;
  for i := 0 to pixels - 1 do begin
    s := src + i * nativeComp;
    case nativeComp of
      1: begin r := s[0]; g := r; b := r; a := 255; end;
      2: begin r := s[0]; g := r; b := r; a := s[1]; end;
      3: begin r := s[0]; g := s[1]; b := s[2]; a := 255; end;
    else
      begin r := s[0]; g := s[1]; b := s[2]; a := s[3]; end;
    end;
    case desired of
      1: dptr[0] := LumaByte(r, g, b);
      2: begin dptr[0] := LumaByte(r, g, b); dptr[1] := Byte(a); end;
      3: begin dptr[0] := Byte(r); dptr[1] := Byte(g); dptr[2] := Byte(b); end;
      4: begin
        dptr[0] := Byte(r); dptr[1] := Byte(g);
        dptr[2] := Byte(b); dptr[3] := Byte(a);
      end;
    end;
    dptr := dptr + desired;
  end;
end;

function Luma16(r, g, b: LongInt): Word;
begin
  Luma16 := Word((r * 77 + g * 150 + b * 29) shr 8);
end;

{ Convert a native-channel 16-bit pixel buffer to desired channels. }
function ConvertChannels16(src: PWord; pixels, nativeComp, desired: LongInt): PWord;
var
  i, r, g, b, a: LongInt;
  s, dptr: PWord;
begin
  ConvertChannels16 := GetMem(pixels * desired * 2);
  dptr := ConvertChannels16;
  for i := 0 to pixels - 1 do begin
    s := src + i * nativeComp;
    case nativeComp of
      1: begin r := s[0]; g := r; b := r; a := 65535; end;
      2: begin r := s[0]; g := r; b := r; a := s[1]; end;
      3: begin r := s[0]; g := s[1]; b := s[2]; a := 65535; end;
    else
      begin r := s[0]; g := s[1]; b := s[2]; a := s[3]; end;
    end;
    case desired of
      1: dptr[0] := Luma16(r, g, b);
      2: begin dptr[0] := Luma16(r, g, b); dptr[1] := Word(a); end;
      3: begin dptr[0] := Word(r); dptr[1] := Word(g); dptr[2] := Word(b); end;
      4: begin
        dptr[0] := Word(r); dptr[1] := Word(g);
        dptr[2] := Word(b); dptr[3] := Word(a);
      end;
    end;
    dptr := dptr + desired;
  end;
end;

{ ---- Alpha premultiplication ---- }

{ Multiply each colour channel by alpha in place. channels is 2 (grey+alpha) or
  4 (rgba); the alpha sample is the last channel. Rounds to nearest. }
procedure PremultiplyAlpha8(buf: PByte; pixels, channels: LongInt);
var
  i, c, a: LongInt;
  p: PByte;
begin
  p := buf;
  for i := 0 to pixels - 1 do begin
    a := p[channels - 1];
    for c := 0 to channels - 2 do
      p[c] := Byte((LongInt(p[c]) * a + 127) div 255);
    p := p + channels;
  end;
end;

procedure PremultiplyAlpha16(buf: PWord; pixels, channels: LongInt);
var
  i, c: LongInt;
  a: Int64;
  p: PWord;
begin
  p := buf;
  for i := 0 to pixels - 1 do begin
    a := p[channels - 1];
    for c := 0 to channels - 2 do
      p[c] := Word((Int64(p[c]) * a + 32767) div 65535);
    p := p + channels;
  end;
end;

{ ---- Decode driver ---- }

function InternalDecode(data: PByte; len: LongInt;
  out width, height, channels: LongInt; desiredChannels: LongInt;
  wide: Boolean): PByte;
var
  ctx: TPng;
  idat, raw, outp: PByte;
  idatLen: LongInt;
  rsz: Int64;
  produced, srcPos, pass, numPasses, elem, finalCh: LongInt;
  area: Int64;
begin
  if (desiredChannels < 0) or (desiredChannels > 4) then
    Die('desiredChannels must be 0..4');

  FillChar(ctx, SizeOf(ctx), 0);
  ctx.input := data;
  ctx.inputLen := len;
  idat := nil;
  raw := nil;
  outp := nil;
  InternalDecode := nil;
  if wide then elem := 2 else elem := 1;

  try
    ParseChunks(ctx, True, idat, idatLen);

    { Reject oversized input before allocating the raw and pixel buffers. }
    if (gMaxWidth > 0) and (ctx.width > gMaxWidth) then
      Die('image width exceeds configured limit');
    if (gMaxHeight > 0) and (ctx.height > gMaxHeight) then
      Die('image height exceeds configured limit');
    if (gMaxPixels > 0)
      and (Int64(ctx.width) * ctx.height > Int64(gMaxPixels)) then
      Die('image pixel count exceeds configured limit');

    area := Int64(ctx.width) * ctx.height;
    if area * ctx.nativeComp * elem > High(LongInt) then Die('image too large');
    rsz := RawSize(ctx);
    if (rsz <= 0) or (rsz > High(LongInt)) then Die('image too large');

    raw := GetMem(LongInt(rsz));
    ctx.src := idat;
    ctx.srcPos := 0;
    ctx.srcEnd := idatLen;
    produced := Inflate(ctx, raw, LongInt(rsz));
    if produced <> LongInt(rsz) then Die('decompressed size mismatch');

    outp := GetMem(LongInt(area) * ctx.nativeComp * elem);
    FillChar(outp^, LongInt(area) * ctx.nativeComp * elem, 0);

    srcPos := 0;
    if ctx.interlace = 1 then numPasses := 7 else numPasses := 1;
    for pass := 0 to numPasses - 1 do begin
      if ctx.interlace = 1 then
        ProcessPass(ctx, raw, srcPos, outp, wide, AdamX[pass], AdamY[pass],
          AdamSX[pass], AdamSY[pass], PassWidth(ctx, pass), PassHeight(ctx, pass))
      else
        ProcessPass(ctx, raw, srcPos, outp, wide, 0, 0, 1, 1,
          ctx.width, ctx.height);
    end;

    FreeMem(raw);
    raw := nil;

    width := ctx.width;
    height := ctx.height;
    channels := ctx.nativeComp;

    if (desiredChannels = 0) or (desiredChannels = ctx.nativeComp) then begin
      InternalDecode := outp;
      outp := nil;
    end else begin
      if area * desiredChannels * elem > High(LongInt) then Die('image too large');
      if wide then
        InternalDecode := PByte(ConvertChannels16(PWord(outp), LongInt(area),
          ctx.nativeComp, desiredChannels))
      else
        InternalDecode := ConvertChannels(outp, LongInt(area), ctx.nativeComp,
          desiredChannels);
      FreeMem(outp);
      outp := nil;
    end;

    if gPremultiply then begin
      finalCh := desiredChannels;
      if finalCh = 0 then finalCh := ctx.nativeComp;
      if (finalCh = 2) or (finalCh = 4) then begin
        if wide then
          PremultiplyAlpha16(PWord(InternalDecode), LongInt(area), finalCh)
        else
          PremultiplyAlpha8(InternalDecode, LongInt(area), finalCh);
      end;
    end;
  finally
    if idat <> nil then FreeMem(idat);
    if raw <> nil then FreeMem(raw);
    if outp <> nil then FreeMem(outp);
  end;
end;

{ ---- Whole-file reader ---- }

function ReadFileBytes(const fileName: String; out len: LongInt): PByte;
var
  f: File;
  got: LongInt;
begin
  ReadFileBytes := nil;
  len := 0;
  Assign(f, fileName);
  {$I-} Reset(f, 1); {$I+}
  if IOResult <> 0 then exit;
  len := FileSize(f);
  if len < 0 then begin Close(f); len := 0; exit; end;
  if len = 0 then begin Close(f); exit; end;
  ReadFileBytes := GetMem(len);
  {$I-} BlockRead(f, ReadFileBytes^, len, got); {$I+}
  Close(f);
  if (IOResult <> 0) or (got <> len) then begin
    FreeMem(ReadFileBytes);
    ReadFileBytes := nil;
    len := 0;
  end;
end;

{ ---- Public API ---- }

function PpngLoadFromMemory(data: PByte; len: LongInt;
  out width, height, channels: LongInt; desiredChannels: LongInt): PByte;
begin
  gReason := '';
  if (data = nil) or (len <= 0) then begin
    gReason := 'empty input';
    exit(nil);
  end;
  try
    PpngLoadFromMemory := InternalDecode(data, len, width, height, channels,
      desiredChannels, False);
  except
    on e: Exception do begin
      gReason := e.Message;
      PpngLoadFromMemory := nil;
    end;
  end;
end;

function PpngLoadFromMemory16(data: PByte; len: LongInt;
  out width, height, channels: LongInt; desiredChannels: LongInt): PWord;
begin
  gReason := '';
  if (data = nil) or (len <= 0) then begin
    gReason := 'empty input';
    exit(nil);
  end;
  try
    PpngLoadFromMemory16 := PWord(InternalDecode(data, len, width, height,
      channels, desiredChannels, True));
  except
    on e: Exception do begin
      gReason := e.Message;
      PpngLoadFromMemory16 := nil;
    end;
  end;
end;

function PpngLoad(const fileName: String;
  out width, height, channels: LongInt; desiredChannels: LongInt): PByte;
var
  buf: PByte;
  len: LongInt;
begin
  gReason := '';
  buf := ReadFileBytes(fileName, len);
  if buf = nil then begin
    gReason := 'cannot read file';
    exit(nil);
  end;
  try
    try
      PpngLoad := InternalDecode(buf, len, width, height, channels,
        desiredChannels, False);
    except
      on e: Exception do begin
        gReason := e.Message;
        PpngLoad := nil;
      end;
    end;
  finally
    FreeMem(buf);
  end;
end;

function PpngLoad16(const fileName: String;
  out width, height, channels: LongInt; desiredChannels: LongInt): PWord;
var
  buf: PByte;
  len: LongInt;
begin
  gReason := '';
  buf := ReadFileBytes(fileName, len);
  if buf = nil then begin
    gReason := 'cannot read file';
    exit(nil);
  end;
  try
    try
      PpngLoad16 := PWord(InternalDecode(buf, len, width, height, channels,
        desiredChannels, True));
    except
      on e: Exception do begin
        gReason := e.Message;
        PpngLoad16 := nil;
      end;
    end;
  finally
    FreeMem(buf);
  end;
end;

function PpngInfoFromMemory(data: PByte; len: LongInt;
  out width, height, channels: LongInt): Boolean;
var
  ctx: TPng;
  idat: PByte;
  idatLen: LongInt;
begin
  gReason := '';
  if (data = nil) or (len <= 0) then begin
    gReason := 'empty input';
    exit(False);
  end;
  FillChar(ctx, SizeOf(ctx), 0);
  ctx.input := data;
  ctx.inputLen := len;
  idat := nil;
  idatLen := 0;
  try
    ParseChunks(ctx, False, idat, idatLen);
    width := ctx.width;
    height := ctx.height;
    channels := ctx.nativeComp;
    PpngInfoFromMemory := True;
  except
    on e: Exception do begin
      gReason := e.Message;
      PpngInfoFromMemory := False;
    end;
  end;
  if idat <> nil then FreeMem(idat);
end;

function PpngInfo(const fileName: String;
  out width, height, channels: LongInt): Boolean;
var
  buf: PByte;
  len: LongInt;
begin
  gReason := '';
  buf := ReadFileBytes(fileName, len);
  if buf = nil then begin
    gReason := 'cannot read file';
    exit(False);
  end;
  try
    PpngInfo := PpngInfoFromMemory(buf, len, width, height, channels);
  finally
    FreeMem(buf);
  end;
end;

procedure PpngSetLimits(maxWidth, maxHeight, maxPixels: LongInt);
begin
  gMaxWidth := maxWidth;
  gMaxHeight := maxHeight;
  gMaxPixels := maxPixels;
end;

procedure PpngSetFlipVertically(flip: Boolean);
begin
  gFlipVertical := flip;
end;

procedure PpngSetPremultiplyAlpha(premultiply: Boolean);
begin
  gPremultiply := premultiply;
end;

procedure PpngFree(pixels: PByte);
begin
  if pixels <> nil then FreeMem(pixels);
end;

procedure PpngFree16(pixels: PWord);
begin
  if pixels <> nil then FreeMem(pixels);
end;

function PpngFailureReason: String;
begin
  PpngFailureReason := gReason;
end;

initialization
  InitCrcTable;

end.
