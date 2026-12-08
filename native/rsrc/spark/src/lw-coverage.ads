with Lw.Rows;       use Lw.Rows;
with Lw.Types;      use Lw.Types;
with Lw.Maps;       use Lw.Maps;
with Lw.Store;      use Lw.Store;
with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Coverage_Fields;

package Lw.Coverage with
  Pure,
  Always_Terminates
is

   function Store_Sum
     (Store : Byte_Array;
      Where : Region_Map;
      Pools : Pool_Array;
      Types : Type_Array;
      Want  : Lw.Coverage_Fields.Field_Kind;
      T     : Stored;
      Row   : Big;
      Depth : Natural)
      return Length
   with
     Pre                => Pools'First = 0 and then Types'First = 0,
     Subprogram_Variant => (Decreases => Table_Id'Pos (Table_Id'Last) + 1 - Depth);

   procedure Typed_Pass
     (Sections   : Section_Array;
      Opaques    : Opaque_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Pools      : Pool_Array;
      Types      : Type_Array;
      Heap_Types : Heap_Types_Array;
      Attributes : Attribute_Row_Array;
      Rows       : in out Coverage_Row_Array)
   with
     Pre => Sections'First = 0 and then Opaques'First = 0 and then Heaps'First = 0 and then Records'First = 0
       and then Pools'First = 0 and then Types'First = 0 and then Heap_Types'First = 0 and then Attributes'First = 0
       and then Rows'First = 0
       and then Sections'Length <= Rows'Length;

   procedure Store_Pass
     (Sections : Section_Array;
      Store    : Byte_Array;
      Where    : Region_Map;
      Pools    : Pool_Array;
      Types    : Type_Array;
      Rows     : in out Coverage_Row_Array)
   with
     Pre => Sections'First = 0 and then Pools'First = 0 and then Types'First = 0 and then Rows'First = 0
       and then Sections'Length <= Rows'Length;

   procedure Finish_Pass (Sections : Section_Array; Inner : U64_Array; Payloads : U32_Array; Rows : in out Coverage_Row_Array)
   with
     Pre => Sections'First = 0 and then Inner'First = 0 and then Payloads'First = 0 and then Rows'First = 0
       and then Sections'Length <= Rows'Length and then Sections'Length <= Inner'Length / 2
       and then Sections'Length <= Payloads'Length;

end Lw.Coverage;
