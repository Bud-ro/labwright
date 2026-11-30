with Ada.Command_Line;
with Ada.Text_IO;
with System;

with Corpus;
with Harness;
with Lw;        use Lw;
with Lw.Octets;
with Lw.Tables; use Lw.Tables;

procedure Lw_Digest is

   use type System.Address;

   Fnv_Offset_Basis : constant U64 := 16#cbf2_9ce4_8422_2325#;
   Fnv_Prime : constant U64 := 16#0000_0100_0000_01b3#;
   Refused : constant String := "refused";
   Hex_Digits : constant String := "0123456789abcdef";
   Digest_Length : constant := 16;
   Hex_Radix : constant := 16;
   Reported_Differences : constant := 10;

   subtype Digest_Text is String (1 .. Digest_Length);

   function Scalar_Size (Kind : Scalar) return Offset is
     (case Kind is
        when Scalar_U8 => 1,
        when Scalar_U16 | Scalar_I16 => Octets.U16_Size,
        when Scalar_U32 | Scalar_I32 => Octets.U32_Size,
        when Scalar_F64 => Octets.U64_Size);

   function Hex (Value : U64) return Digest_Text is
      Result : Digest_Text;
      Rest   : U64 := Value;
   begin
      for I in reverse Result'Range loop
         Result (I) := Hex_Digits (Natural (Rest mod Hex_Radix) + 1);
         Rest := Rest / Hex_Radix;
      end loop;
      return Result;
   end Hex;

   function Digest (Block : System.Address) return Digest_Text is
      Doc    : constant Bytes (0 .. Harness.Block_Size (Block) - 1) with Import, Address => Block;
      Hash   : U64 := Fnv_Offset_Basis;
      Start  : Offset;
      Length : Offset;
      Count  : U64;
   begin
      for Column in Column_Id loop
         Start := Harness.Column_At (Doc, Column);
         Length := Harness.Column_Length (Doc, Column) * Scalar_Size (Column_Scalar (Column));
         Count := U64 (Length);
         for Unused in 1 .. Octets.U64_Size loop
            Hash := (Hash xor (Count mod 2 ** U8_Bits)) * Fnv_Prime;
            Count := Count / 2 ** U8_Bits;
         end loop;
         for I in Start .. Start + Length - 1 loop
            Hash := (Hash xor U64 (Doc (I))) * Fnv_Prime;
         end loop;
      end loop;
      return Hex (Hash);
   end Digest;

   function Digest_Of (Path : String) return String is
      File    : Corpus.Bytes_Access := Corpus.Read_Vi (Path);
      Outcome : constant Harness.Outcome := Harness.Parse (File.all, Flags => Parse_Flag_Heaps);
   begin
      Corpus.Free (File);
      if Outcome.Result /= Ok or else Outcome.Block = System.Null_Address then
         return Refused;
      end if;
      return Result : constant String := Digest (Outcome.Block) do
         Harness.Free (Outcome.Block);
      end return;
   end Digest_Of;

   Expected  : Ada.Text_IO.File_Type;
   Matched   : Natural := 0;
   Differing : Natural := 0;

begin
   if Ada.Command_Line.Argument_Count /= 2 then
      Ada.Text_IO.Put_Line ("usage: lw_digest <directory> <digests>");
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
      return;
   end if;
   declare
      Paths : constant Corpus.Path_Vectors.Vector := Corpus.List (Ada.Command_Line.Argument (1), Snippets => True);
   begin
      Ada.Text_IO.Open (Expected, Ada.Text_IO.In_File, Ada.Command_Line.Argument (2));
      for Path of Paths loop
         if Ada.Text_IO.End_Of_File (Expected) then
            Differing := Differing + 1;
         else
            declare
               Wanted : constant String := Ada.Text_IO.Get_Line (Expected);
               Found  : constant String := Digest_Of (Path);
            begin
               if Wanted = Found then
                  Matched := Matched + 1;
               else
                  Differing := Differing + 1;
                  if Differing <= Reported_Differences then
                     Ada.Text_IO.Put_Line (Path & ": expected " & Wanted & ", found " & Found);
                  end if;
               end if;
            end;
         end if;
      end loop;
      while not Ada.Text_IO.End_Of_File (Expected) loop
         Ada.Text_IO.Skip_Line (Expected);
         Differing := Differing + 1;
      end loop;
      Ada.Text_IO.Close (Expected);
      Ada.Text_IO.Put_Line
        ("files=" & Paths.Length'Image & " matched=" & Matched'Image & " differing=" & Differing'Image);
   end;
   if Differing /= 0 then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Lw_Digest;
