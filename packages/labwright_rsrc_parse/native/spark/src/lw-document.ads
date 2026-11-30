with Lw.Container;
with Lw.Octets;
with Lw.Tables;

package Lw.Document with
  Pure,
  Always_Terminates
is

   use type Lw.Tables.Column_Id;
   use type Lw.Tables.Scalar;

   Size_At : constant := 0;
   Column_Offsets_At : constant := Octets.U64_Size;
   Column_Lengths_At : constant := Column_Offsets_At + Octets.U64_Size * Tables.Column_Count;
   Header_Bytes : constant := Column_Lengths_At + Octets.U64_Size * Tables.Column_Count;

   Max_Length : constant := 2 ** 58;
   Max_Document_Bytes : constant := 2 ** 61;
   Max_Scalar_Bytes : constant := Octets.U64_Size;

   type Table_Counts is array (Tables.Table_Id) of Offset;
   type Column_Offsets is array (Tables.Column_Id) of Offset;

   type Layout is record
      Offsets : Column_Offsets;
      Lengths : Column_Offsets;
      Gaps    : Column_Offsets;
      Size    : Offset;
   end record;

   function Scalar_Bytes (Kind : Tables.Scalar; Count : Offset) return Offset is
     (case Kind is
        when Tables.Scalar_U8 => Count,
        when Tables.Scalar_U16 | Tables.Scalar_I16 => Octets.U16_Size * Count,
        when Tables.Scalar_U32 | Tables.Scalar_I32 => Octets.U32_Size * Count,
        when Tables.Scalar_F64 => Octets.U64_Size * Count)
   with Pre => Count <= Max_Length;

   function Column_Bytes (L : Layout; Column : Tables.Column_Id) return Offset is
     (Scalar_Bytes (Tables.Column_Scalar (Column), L.Lengths (Column)))
   with Pre => L.Lengths (Column) <= Max_Length;

   function Placed (L : Layout; Column : Tables.Column_Id) return Boolean is
     (L.Lengths (Column) <= Max_Length
      and then L.Gaps (Column) < Max_Scalar_Bytes
      and then L.Offsets (Column) - L.Gaps (Column) >= Header_Bytes
      and then L.Offsets (Column) <= L.Size
      and then Column_Bytes (L, Column) <= L.Size - L.Offsets (Column));

   function Well_Formed (L : Layout) return Boolean is
     (L.Size <= Max_Document_Bytes
      and then (for all C in Tables.Column_Id => L.Lengths (C) <= Max_Length)
      and then (for all C in Tables.Column_Id => L.Gaps (C) < Max_Scalar_Bytes)
      and then (for all C in Tables.Column_Id => L.Offsets (C) - L.Gaps (C) >= Header_Bytes)
      and then (for all C in Tables.Column_Id => L.Offsets (C) <= L.Size)
      and then (for all C in Tables.Column_Id => Column_Bytes (L, C) <= L.Size - L.Offsets (C)));

   procedure Compute
     (Counts          : Table_Counts;
      File_Length     : Offset;
      Inflated_Length : Offset;
      Strings_Length  : Offset;
      L               : out Layout;
      Fits            : out Boolean)
   with
     Post =>
       (if Fits
        then
          Well_Formed (L)
          and then (for all C in Tables.Table_Column_Id => L.Lengths (C) = Counts (Tables.Column_Table (C)))
          and then L.Lengths (Tables.Col_Arena_File) = File_Length
          and then L.Lengths (Tables.Col_Arena_Inflated) = Inflated_Length
          and then L.Lengths (Tables.Col_Arena_Strings) = Strings_Length);

   function Parsed_Counts (Block_Count : Offset; Section_Count : Offset) return Table_Counts is
     ([Tables.Container_Table => 1,
       Tables.Block_Table     => Block_Count,
       Tables.Section_Table   => Section_Count,
       others                 => 0]);

   function Loose_Counts (Section_Count : Offset) return Table_Counts is
     ([Tables.Section_Table => Section_Count, others => 0]);

   procedure Seal
     (File            : Bytes;
      H               : Container.Header;
      Has_Container   : Boolean;
      Rows            : Container.Section_Table;
      Inflated        : Bytes;
      Inflated_Length : Offset;
      Block           : in out Bytes;
      Sealed          : out Boolean)
   with
     Pre => (if Has_Container then Container.Valid_Header (File, H));

   type View is record
      File_At     : Offset;
      File_Length : Offset;
      Sec_Rels_At : Offset;
      Own         : Offset;
   end record;

   function Valid_View (Doc : Bytes; V : View) return Boolean is
     (V.File_Length <= Tables.Max_File_Bytes
      and then Octets.Fits (Doc, V.File_At, V.File_Length)
      and then V.Own <= U32_Last
      and then V.Sec_Rels_At <= Doc'Length
      and then Octets.U32_Size * V.Own <= Doc'Length - V.Sec_Rels_At);

   procedure Open (Doc : Bytes; V : out View; Valid : out Boolean) with
     Post => (if Valid then Valid_View (Doc, V));

end Lw.Document;
