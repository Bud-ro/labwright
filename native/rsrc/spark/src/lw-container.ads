with Lw.Rows;  use Lw.Rows;
with Lw.Build; use Lw.Build;

package Lw.Container with
  Pure,
  Always_Terminates
is

   Magic : constant Byte_Array := [16#52#, 16#53#, 16#52#, 16#43#, 16#0d#, 16#0a#];

   Header_Len : constant := 32;
   Data_Offset : constant := Header_Len;
   Word : constant := 4;
   Pad_Unit : constant := 4;

   Format_At : constant := 6;
   Kind_At : constant := 8;
   Creator_At : constant := 12;
   Info_Offset_At : constant := 16;
   Info_Size_At : constant := 20;
   Data_Offset_At : constant := 24;
   Data_Size_At : constant := 28;

   Reserved_At : constant := Header_Len;
   Reserved_Count : constant := 3;
   Reserved_Last_Value : constant := 32;
   Block_List_Rel_At : constant := 16#2c#;
   Name_Table_Rel_At : constant := 16#30#;
   Block_List : constant := 16#34#;
   Entries : constant := Block_List + Word;

   Entry_Size : constant := 12;
   Entry_Tag : constant := 0;
   Entry_Count_Minus1 : constant := 4;
   Entry_Desc_Rel : constant := 8;

   Descriptor_Size : constant := 20;
   Descriptor_Id : constant := 0;
   Descriptor_Name_Offset : constant := 4;
   Descriptor_Word8_At : constant := 8;
   Descriptor_Sec_Rel : constant := 12;
   Descriptor_Word16_At : constant := 16;

   Unnamed : constant U32 := U32'Last;

   function Pad_Len (At_Offset : Big) return Big is ((Pad_Unit - At_Offset mod Pad_Unit) mod Pad_Unit) with
     Pre => At_Offset >= 0, Post => Pad_Len'Result in 0 .. Pad_Unit - 1;

   function Has_Magic (B : Byte_Array) return Boolean is
     (B'First = 0 and then B'Length >= Magic'Length and then (for all I in Magic'Range => B (I) = Magic (I)));

   type Layout is record
      Info_Offset   : Length;
      Info_Size     : Length;
      Names_At      : Length;
      Block_Count   : Length;
      Section_Count : Length;
   end record;

   procedure Measure (Image : Byte_Array; Shape : out Layout; State : out Status) with
     Pre => Image'First = 0,
     Post => (if State = Ok then Shape.Block_Count >= 1 and then Shape.Block_Count <= Shape.Section_Count
                and then Shape.Info_Offset >= Data_Offset
                and then Fits (Image'Length, Shape.Info_Offset, Shape.Info_Size)
                and then Shape.Names_At <= Shape.Info_Size and then Shape.Info_Size >= Entries
                and then Entries + Shape.Block_Count * Entry_Size <= Shape.Info_Size);

   procedure Read
     (Image           : Byte_Array;
      Wrap            : Wrapper;
      File            : out Rows.File_Row;
      Sections        : in out Section_Array;
      Stored_At       : in out U32_Array;
      Stored_Len      : in out U32_Array;
      Sec_Rel         : in out U32_Array;
      Name_At         : in out U32_Array;
      Order           : in out U32_Array;
      Key             : in out U64_Array;
      Deviations      : in out Deviation_Array;
      Deviation_Count : in out Length;
      Pool            : in out Byte_Array;
      Pool_Len        : in out Length;
      State           : out Status)
   with
     Pre  => Image'First = 0 and then Sections'First = 0 and then Stored_At'First = 0 and then Stored_Len'First = 0
       and then Sec_Rel'First = 0 and then Name_At'First = 0 and then Order'First = 0 and then Key'First = 0
       and then Deviations'First = 0 and then Pool'First = 0 and then Deviation_Count <= Deviations'Length
       and then Pool_Len <= Pool'Length,
     Post => Deviation_Count <= Deviations'Length and then Pool_Len <= Pool'Length;

end Lw.Container;
