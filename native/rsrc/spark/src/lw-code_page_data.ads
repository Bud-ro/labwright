package Lw.Code_Page_Data with
  Pure
is

   Word_Count : constant := 73261;

   Shift_Jis_First : constant := 0;
   Shift_Jis_Count : constant := 11280;
   Shift_Jis_At : constant := 0;

   Gbk_First : constant := 0;
   Gbk_Count : constant := 23940;
   Gbk_At : constant := 11280;

   Big5_First : constant := 5024;
   Big5_Count : constant := 13973;
   Big5_At : constant := 35220;

   Euc_Kr_First : constant := 0;
   Euc_Kr_Count : constant := 23940;
   Euc_Kr_At : constant := 49193;

   Windows_1252_First : constant := 0;
   Windows_1252_Count : constant := 128;
   Windows_1252_At : constant := 73133;

   First_Digit : constant Character := '0';
   Radix       : constant := 2 ** 6;
   Word_Chars  : constant := 3;
   Part_Words  : constant := 12288;
   Part_Count  : constant := 6;

   subtype Part_Index is Positive range 1 .. Part_Count;

   subtype Part_Char is Positive range 1 .. Part_Words * Word_Chars;

   function Char_At (Part : Part_Index; At_Char : Part_Char) return Character;

   function Wide_Code_Point (Page_At : Natural; Pointer : Natural) return U32 is
     (if Page_At = Big5_At and then Pointer = 11205 then 16#200CC#
      elsif Page_At = Big5_At and then Pointer = 11207 then 16#2008A#
      elsif Page_At = Big5_At and then Pointer = 11213 then 16#27607#
      else 0);

end Lw.Code_Page_Data;
