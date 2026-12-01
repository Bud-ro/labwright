with Lw.Consistency;
with Lw.Container;
with Lw.Heap;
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

   function Counts
     (Containers : Offset; Blocks : Offset; Sections : Offset; Walked : Heap.Tally) return Table_Counts
   is ([Tables.Container_Table        => Containers,
        Tables.Block_Table            => Blocks,
        Tables.Section_Table          => Sections,
        Tables.Heap_Table             => Walked.Heaps,
        Tables.Object_Table           => Walked.Objects,
        Tables.Object_Bounds_Table    => Walked.Bounds,
        Tables.Object_Color_Table     => Walked.Colors,
        Tables.Object_Detail_Table    => Walked.Details,
        Tables.Ref_Table              => Walked.Refs,
        Tables.Text_Run_Table         => Walked.Text_Runs,
        Tables.Item_Table             => Walked.Items,
        Tables.Selector_Range_Table   => Walked.Selector_Ranges,
        Tables.Selector_String_Table  => Walked.Selector_Strings,
        Tables.Plot_Name_Table        => Walked.Plot_Names,
        Tables.Plot_Color_Table       => Walked.Plot_Colors,
        Tables.Bd_Constant_Table      => Walked.Constants,
        Tables.Bd_Frames_Table        => Walked.Frame_Rows,
        Tables.Bd_Signal_Table        => Walked.Signals,
        Tables.Bd_Primitive_Table     => Walked.Primitives,
        Tables.Bd_Foreign_Call_Table  => Walked.Calls,
        Tables.Fp_Numeric_Range_Table => Walked.Numerics,
        Tables.Fp_Graph_Table         => Walked.Graphs]);

   procedure Seal
     (File             : Bytes;
      H                : Container.Header;
      Has_Container    : Boolean;
      Rows             : Container.Section_Table;
      Inflated         : Bytes;
      Inflated_Length  : Offset;
      Heaps            : Heap.Heap_Table;
      Objects          : Heap.Object_Table;
      Bounds           : Heap.Bounds_Table;
      Colors           : Heap.Color_Table;
      Details          : Heap.Detail_Table;
      Refs             : Heap.Ref_Table;
      Text_Runs        : Heap.Text_Run_Table;
      Items            : Heap.Item_Table;
      Selector_Ranges  : Heap.Selector_Range_Table;
      Selector_Strings : Heap.Selector_String_Table;
      Plot_Names       : Heap.Plot_Name_Table;
      Plot_Colors      : Heap.Plot_Color_Table;
      Constants        : Heap.Constant_Table;
      Frame_Rows       : Heap.Frames_Table;
      Signals          : Heap.Signal_Table;
      Primitives       : Heap.Primitive_Table;
      Calls            : Heap.Foreign_Call_Table;
      Numerics         : Heap.Numeric_Range_Table;
      Graphs           : Heap.Graph_Table;
      Strings          : Bytes;
      Block            : in out Bytes;
      Sealed           : out Boolean)
   with
     Pre =>
       (if Has_Container then Container.Valid_Header (File, H))
       and then
         Consistency.Holds
           (Rows,
            Heaps,
            Objects,
            Bounds,
            Colors,
            Details,
            Refs,
            Text_Runs,
            Items,
            Selector_Ranges,
            Selector_Strings,
            Plot_Names,
            Plot_Colors,
            Constants,
            Frame_Rows,
            Signals,
            Primitives,
            Calls,
            Numerics,
            Graphs,
            Strings'Length);

   function Is_Word (Kind : Tables.Scalar) return Boolean is (Kind in Tables.Scalar_U32 | Tables.Scalar_I32);

   procedure Other_Row_Kept
     (Before : Bytes; After : Bytes; L : Layout; Column : Tables.Column_Id; Row : Offset; Other : Offset)
   with
     Ghost,
     Pre  =>
       Well_Formed (L)
       and then L.Size = Before'Length
       and then Is_Word (Tables.Column_Scalar (Column))
       and then Row < L.Lengths (Column)
       and then Other < L.Lengths (Column)
       and then Other /= Row
       and then
         Octets.Unchanged_Outside (Before, After, L.Offsets (Column) + Octets.U32_Size * Row, Octets.U32_Size),
     Post =>
       Octets.Host_U32 (After, L.Offsets (Column) + Octets.U32_Size * Other)
       = Octets.Host_U32 (Before, L.Offsets (Column) + Octets.U32_Size * Other);

   type View is record
      File_At     : Offset;
      File_Length : Offset;
      Sec_Rels_At : Offset;
      Sections    : Offset;
   end record;

   function Valid_View (Doc : Bytes; V : View) return Boolean is
     (V.File_Length <= Tables.Max_File_Bytes
      and then Octets.Fits (Doc, V.File_At, V.File_Length)
      and then V.Sections <= U32_Last
      and then V.Sec_Rels_At <= Doc'Length
      and then Octets.U32_Size * V.Sections <= Doc'Length - V.Sec_Rels_At);

   procedure Open (Doc : Bytes; V : out View; Valid : out Boolean) with
     Post => (if Valid then Valid_View (Doc, V));

end Lw.Document;
