with Lw.Octets;
with Lw.Tables;

package Lw.Envelope with
  Pure,
  Always_Terminates
is

   Stream_At : constant := 4;
   Flags_At : constant := 5;
   Min_Length : constant := 6;
   Header_Length : constant := 2;
   Checksum_Length : constant := 4;
   Min_Stream_Length : constant := Header_Length + Checksum_Length;
   Method_And_Window : constant U8 := 16#78#;
   Check_Modulus : constant := 31;
   Preset_Dictionary : constant U8 := 16#20#;
   Max_Expansion : constant := 1032;

   function Has_Stream_Header (File : Bytes; At_Offset : Offset; Length : Offset) return Boolean with
     Pre  => Octets.Fits (File, At_Offset, Length),
     Post => (if Has_Stream_Header'Result then Length >= Stream_At + Min_Stream_Length);

   function Declared_Length (File : Bytes; At_Offset : Offset; Length : Offset) return Optional_Offset with
     Pre  => Octets.Fits (File, At_Offset, Length),
     Post =>
       Declared_Length'Result <= Tables.Max_Inflated_Bytes
       and then (if Declared_Length'Result /= None then Length >= Stream_At + Min_Stream_Length);

end Lw.Envelope;
