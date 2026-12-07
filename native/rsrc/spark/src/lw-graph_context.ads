with Lw.Rows;       use Lw.Rows;
with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Graph_Work; use Lw.Graph_Work;
with Lw.Oid_Index;

package Lw.Graph_Context with
  Pure,
  Always_Terminates
is

   function Shaped
     (Objects : Object_Row_Array; Facts : Facts_Array; Key : U64_Array; Order : U32_Array) return Boolean
   is (Key'First = 0 and then Order'First = 0 and then Objects'First = 0 and then Facts'First = 0
     and then Facts'Length = Objects'Length
       and then Lw.Oid_Index.Ready (Key, Order, Objects'Length));

   function Predates (Sections : Section_Array; Versions : Version_Row_Array) return Boolean with
     Pre => Versions'First = 0;

   procedure Build
     (Sections   : Section_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      References : Reference_Row_Array;
      Facts      : out Facts_Array;
      Ref_Rows   : in out U32_Array;
      Scopes     : in out Graph_Scope_Array;
      Key        : in out U64_Array;
      Order      : in out U32_Array;
      Ok         : out Boolean)
   with
     Pre  => Sections'First = 0 and then Heaps'First = 0 and then Records'First = 0 and then Pool'First = 0
       and then Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Objects'First = 0
       and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then References'First = 0 and then Ref_Rows'Length = References'Length and then Scopes'First = 0
       and then Key'Length >= Objects'Length and then Order'Length >= Objects'Length,
     Post => (if Ok then Shaped (Objects, Facts, Key, Order));

end Lw.Graph_Context;
