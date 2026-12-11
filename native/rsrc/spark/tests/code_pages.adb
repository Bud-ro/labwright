with Ada.Streams;   use Ada.Streams;
with Ada.Text_IO;   use Ada.Text_IO;
with GNAT.SHA256;
with Lw;            use Lw;
with Lw.Encodings;  use Lw.Encodings;
with Lw.Utf8;       use Lw.Utf8;
with Lw.Code_Pages; use Lw.Code_Pages;
with Lw.Imports;

procedure Code_Pages is

   Failures : Natural := 0;
   Checks   : Natural := 0;
   Table    : Page_Table renames Lw.Imports.Code_Page_Table;

   type Octets is array (Positive range <>) of U8;

   function Of_Text (Text : String) return Octets is
     [for K in Text'Range => U8 (Character'Pos (Text (K)))];

   procedure Expect (E : Encoding; Source : Octets; Want : Octets; Fallback : Boolean; What : String) is
      Pool   : Byte_Array (0 .. Source'Length - 1);
      Into   : Byte_Array (0 .. Max_Growth * Source'Length);
      Used   : Length := 0;
      Result : Outcome;
   begin
      for K in Source'Range loop
         Pool (Big (K - Source'First)) := Source (K);
      end loop;
      Convert (Table, E, Pool, (First => 0, Len => U32 (Source'Length)), Into, Used, Result);
      Checks := Checks + 1;
      if Result /= (if Fallback then Fell_Back else Read) or else Used /= Want'Length
        or else (for some K in Want'Range => Into (Big (K - Want'First)) /= Want (K))
      then
         Failures := Failures + 1;
         Put_Line ("FAIL " & What);
      end if;
   end Expect;

   procedure Expect_Digest is
      Bytes : Stream_Element_Array (0 .. 2 * Word_Count - 1);
   begin
      for K in Table'Range loop
         Bytes (Stream_Element_Offset (2 * K)) := Stream_Element (Table (K) mod U8_Modulus);
         Bytes (Stream_Element_Offset (2 * K + 1)) := Stream_Element (Table (K) / U8_Modulus);
      end loop;
      Checks := Checks + 1;
      if GNAT.SHA256.Digest (Bytes) /= Table_Digest then
         Failures := Failures + 1;
         Put_Line ("FAIL the code page table is not the one of Lw.Code_Pages.Table_Digest");
      end if;
   end Expect_Digest;

begin
   Expect_Digest;
   Expect (Shift_Jis, [16#95#, 16#b6#, 16#8e#, 16#9a#, 16#97#, 16#f1#],
           [16#e6#, 16#96#, 16#87#, 16#e5#, 16#ad#, 16#97#, 16#e5#, 16#88#, 16#97#], False, "Shift-JIS kanji");
   Expect (Shift_Jis, [16#b1#, 16#b2#], [16#ef#, 16#bd#, 16#b1#, 16#ef#, 16#bd#, 16#b2#], False, "Shift-JIS halfwidth kana");
   Expect (Gbk, [16#ca#, 16#b1#, 16#bc#, 16#e4#], [16#e6#, 16#97#, 16#b6#, 16#e9#, 16#97#, 16#b4#], False, "GBK hanzi");
   Expect (Big5, [16#bc#, 16#c6#, 16#ad#, 16#c8#], [16#e6#, 16#95#, 16#b8#, 16#e5#, 16#80#, 16#bc#], False, "Big5 hanzi");
   Expect (Euc_Kr, [16#b8#, 16#bc#, 16#c0#, 16#ba#], [16#eb#, 16#a7#, 16#91#, 16#ec#, 16#9d#, 16#80#], False, "EUC-KR hangul");
   Expect (Windows_1252, Of_Text ("Caf") & [16#e9#, 16#20#, 16#80#],
           Of_Text ("Caf") & [16#c3#, 16#a9#, 16#20#, 16#e2#, 16#82#, 16#ac#], False, "Windows-1252");
   Expect (Utf_8, Of_Text ("P") & [16#c3#, 16#a9#] & Of_Text ("ter"), Of_Text ("P") & [16#c3#, 16#a9#] & Of_Text ("ter"),
           False, "UTF-8");
   Expect (Shift_Jis, Of_Text ("No") & [16#a0#] & Of_Text ("break"), Of_Text ("No") & [16#c2#, 16#a0#] & Of_Text ("break"),
           True, "Shift-JIS falls back to Windows-1252");
   Expect (Utf_8, Of_Text ("m") & [16#b3#], Of_Text ("m") & [16#c2#, 16#b3#], True, "UTF-8 falls back to Windows-1252");
   Expect (Gbk, [16#ff#], [16#c3#, 16#bf#], True, "GBK falls back to Windows-1252");
   Put_Line ("code page checks" & Checks'Image & "  failures" & Failures'Image);
   if Failures /= 0 then
      raise Program_Error;
   end if;
end Code_Pages;
