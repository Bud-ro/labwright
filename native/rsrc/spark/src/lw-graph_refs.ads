with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Graph_Work;  use Lw.Graph_Work;
with Lw.Graph_Query; use Lw.Graph_Query;
with Lw.Oid_Index;

package Lw.Graph_Refs with
  Pure,
  Always_Terminates
is

   function Linked
     (Objects : Object_Row_Array; Facts : Facts_Array; Ref_Rows : U32_Array; References : Reference_Row_Array;
      Key     : U64_Array; Order : U32_Array) return Boolean
   is (Key'First = 0 and then Order'First = 0 and then Objects'First = 0 and then Facts'First = 0
     and then Facts'Length = Objects'Length
       and then References'First = 0 and then Ref_Rows'First = 0
         and then Lw.Oid_Index.Ready (Key, Order, Objects'Length));

   function Find (Objects : Object_Row_Array; Key : U64_Array; Order : U32_Array; Oid : U32) return Maybe_Row with
     Pre  => Key'First = 0 and then Order'First = 0 and then Objects'First = 0
       and then Lw.Oid_Index.Ready (Key, Order, Objects'Length),
     Post => Find'Result = No_Row or else Has_Row (Objects, Find'Result);

   function Find_Near
     (Objects : Object_Row_Array; Facts : Facts_Array; Key : U64_Array; Order : U32_Array; R : Big; Oid : U32)
      return Maybe_Row
   with
     Pre  => Key'First = 0 and then Order'First = 0 and then Has_Row (Objects, R) and then Facts'First = 0
       and then Facts'Length = Objects'Length
       and then Lw.Oid_Index.Ready (Key, Order, Objects'Length),
     Post => Find_Near'Result = No_Row or else Has_Row (Objects, Find_Near'Result);

   procedure First_Ref
     (Facts : Facts_Array; Ref_Rows : U32_Array; References : Reference_Row_Array; R : Big; Kind : U32;
      Found : out Boolean; Oid : out U32)
   with
     Pre => Ref_Rows'First = 0 and then Facts'First = 0 and then R in 0 .. Facts'Length - 1
       and then References'First = 0;

   function Has_Ref
     (Facts : Facts_Array; Ref_Rows : U32_Array; References : Reference_Row_Array; R : Big; Kind : U32; Oid : U32)
      return Boolean
   with
     Pre => Ref_Rows'First = 0 and then Facts'First = 0 and then R in 0 .. Facts'Length - 1
       and then References'First = 0;

end Lw.Graph_Refs;
