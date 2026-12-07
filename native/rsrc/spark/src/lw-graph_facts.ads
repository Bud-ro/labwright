with Lw.Rows;       use Lw.Rows;
with Lw.Heap_Ids;   use Lw.Heap_Ids;
with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Graph_Work; use Lw.Graph_Work;

package Lw.Graph_Facts with
  Pure,
  Always_Terminates
is

   type Scan_State is record
      Next    : Length;
      Depth   : Length;
      Capture : U32;
      Indexed : U32;
      Kind    : Heap_Kind;
      Ranges  : U32;
      Failed  : Boolean;
   end record;

   procedure Scan_Heap
     (Records : Record_Array;
      Pool    : Byte_Array;
      First   : U32;
      Count   : U32;
      Objects : Object_Row_Array;
      Facts   : in out Facts_Array;
      Scopes  : in out Graph_Scope_Array;
      S       : in out Scan_State)
   with
     Pre  => Records'First = 0 and then Pool'First = 0 and then Objects'First = 0 and then Facts'First = 0
       and then Facts'Length = Objects'Length
       and then Scopes'First = 0 and then S.Depth <= Scopes'Length,
     Post => S.Depth <= Scopes'Length and then S.Next >= S.Next'Old and then S.Ranges = S.Ranges'Old
       and then S.Kind = S.Kind'Old;

   function Record_Text (Pool : Byte_Array; At_Offset : Big; Len : Big) return Boolean with
     Pre => Pool'First = 0 and then Fits (Pool'Length, At_Offset, Len);

   function Record_Path (Pool : Byte_Array; At_Offset : Big; Len : Big) return Boolean with
     Pre => Pool'First = 0 and then Fits (Pool'Length, At_Offset, Len);

end Lw.Graph_Facts;
