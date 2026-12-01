with Lw.Octets;
with Lw.Tables;

package Lw.Container with
  Pure,
  Always_Terminates
is

   use type Lw.Tables.Status;

   Header_Size : constant := 32;
   Max_Block_Count : constant := 100_000;
   Magic_Length : constant := 6;

   Format_Version_At : constant := 6;
   File_Type_At : constant := 8;
   Creator_At : constant := 12;
   Info_Offset_At : constant := 16;
   Info_Size_At : constant := 20;
   Data_Offset_At : constant := 24;
   Data_Size_At : constant := 28;

   Block_List_Rel_At : constant := 16#2c#;
   Name_Table_Rel_At : constant := 16#30#;
   Min_Block_List_Rel : constant := 16#34#;

   Word_Size : constant := Octets.Be32_Size;

   Block_Entry_Size : constant := 12;
   Block_Tag_At : constant := 0;
   Block_Section_Count_Minus1_At : constant := 4;
   Block_Desc_Rel_At : constant := 8;

   Descriptor_Size : constant := 20;
   Descriptor_Section_Id_At : constant := 0;
   Descriptor_Name_Offset_At : constant := 4;
   Descriptor_Word8_At : constant := 8;
   Descriptor_Sec_Rel_At : constant := 12;
   Descriptor_Word16_At : constant := 16;

   Unnamed : constant U32 := 16#ffff_ffff#;

   Max_Names_At : constant := 2 * U32_Last;

   subtype Section_Table is Tables.Section_Rows with
     Predicate => Section_Table'First = 0;

   type Header is record
      Info_Offset : Offset;
      Data_Offset : Offset;
      Data_Size   : Offset;
      Count       : Offset;
      Count_Pos   : Offset;
      Entries     : Offset;
      Block_Count : Offset;
      Names_At    : Optional_Offset;
   end record;

   function Valid_Header (File : Bytes; H : Header) return Boolean is
     (File'Length in Header_Size .. Tables.Max_File_Bytes
      and then H.Info_Offset <= U32_Last
      and then H.Data_Offset <= U32_Last
      and then H.Data_Size <= U32_Last
      and then H.Count <= Max_Block_Count
      and then H.Block_Count <= H.Count + 1
      and then H.Entries in Word_Size .. File'Length
      and then H.Count_Pos = H.Entries - Word_Size
      and then H.Names_At <= Max_Names_At
      and then H.Block_Count * Block_Entry_Size <= File'Length - H.Entries);

   function Max_Descriptor_Reads (File : Bytes) return Offset is (File'Length / Descriptor_Size + 1);

   function Max_Section_Rows (File : Bytes) return Offset is (Max_Descriptor_Reads (File));

   function Has_Magic (File : Bytes; At_Offset : Offset) return Boolean with
     Pre => Octets.Fits (File, At_Offset, Magic_Length);

   procedure Read_Header (File : Bytes; H : out Header; Result : out Tables.Status; Detail : out U64) with
     Post => (if Result = Tables.Ok then Valid_Header (File, H));

   function Stored_In_File (Row : Tables.Section_Row; File_Length : Offset) return Boolean is
     (Offset (Row.Stored_At) <= File_Length and then Offset (Row.Stored_Len) <= File_Length - Offset (Row.Stored_At));

   function Named_In_File (Row : Tables.Section_Row; File_Length : Offset) return Boolean is
     (Offset (Row.Name_Len) <= Octets.Max_Pascal_Length
      and then Offset (Row.Name_At) <= File_Length
      and then Offset (Row.Name_Len) <= File_Length - Offset (Row.Name_At));

   function Rows_Stored (Rows : Section_Table; Count : Offset; File_Length : Offset) return Boolean is
     (for all I in Rows'Range => (if I < Count then Stored_In_File (Rows (I), File_Length)));

   function Rows_Named (Rows : Section_Table; Count : Offset; File_Length : Offset) return Boolean is
     (for all I in Rows'Range => (if I < Count then Named_In_File (Rows (I), File_Length)));

   procedure Count_Sections
     (File : Bytes; H : Header; Count : out Offset; Declared : out Offset; Result : out Tables.Status; Detail : out U64)
   with
     Pre  => Valid_Header (File, H),
     Post => Count <= Max_Section_Rows (File) and then Declared <= Tables.Max_Inflated_Bytes;

   procedure Read_Sections
     (File   : Bytes;
      H      : Header;
      Rows   : in out Section_Table;
      Count  : out Offset;
      Result : out Tables.Status;
      Detail : out U64)
   with
     Pre  => Valid_Header (File, H),
     Post =>
       Count <= Max_Section_Rows (File)
       and then Rows_Stored (Rows, Count, File'Length)
       and then Rows_Named (Rows, Count, File'Length);

   procedure Container_Name (File : Bytes; H : Header; Name_At : out Offset; Name_Length : out Offset) with
     Pre  => Valid_Header (File, H),
     Post => Name_Length <= Octets.Max_Pascal_Length and then Octets.Fits (File, Name_At, Name_Length);

   type Info_Layout is record
      Info_At          : Offset;
      Info_Length      : Offset;
      Data_Offset      : Offset;
      Block_List_Rel   : Offset;
      Block_Count      : Offset;
      Descriptors_At   : Offset;
      Descriptor_Count : Offset;
   end record;

   function Block_List_End (L : Info_Layout) return Offset is
     (L.Block_List_Rel + Word_Size + L.Block_Count * Block_Entry_Size)
   with Pre => L.Block_List_Rel <= U32_Last and then L.Block_Count <= Max_Block_Count + 1;

   function Valid_Layout (File : Bytes; L : Info_Layout) return Boolean is
     (File'Length in Header_Size .. Tables.Max_File_Bytes
      and then L.Data_Offset >= Header_Size
      and then L.Data_Offset <= L.Info_At
      and then L.Info_At <= File'Length
      and then L.Info_At = Octets.Word (File, Info_Offset_At)
      and then L.Info_Length = File'Length - L.Info_At
      and then L.Block_List_Rel >= Name_Table_Rel_At
      and then L.Block_List_Rel <= U32_Last
      and then L.Block_Count in 1 .. Max_Block_Count + 1
      and then Block_List_End (L) <= L.Info_Length
      and then L.Descriptors_At = Block_List_End (L)
      and then L.Descriptor_Count <= L.Info_Length
      and then L.Descriptor_Count * Descriptor_Size <= L.Info_Length - L.Descriptors_At);

   procedure Read_Info_Layout (File : Bytes; L : out Info_Layout; Result : out Tables.Status; Detail : out U64) with
     Post => (if Result = Tables.Ok then Valid_Layout (File, L));

end Lw.Container;
