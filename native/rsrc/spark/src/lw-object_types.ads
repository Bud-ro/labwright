with Lw.Rows;         use Lw.Rows;
with Lw.Maps;         use Lw.Maps;
with Lw.Types;        use Lw.Types;
with Lw.Table_Rows;   use Lw.Table_Rows;
with Lw.Object_Work;  use Lw.Object_Work;
with Lw.Oid_Index;    use Lw.Oid_Index;

package Lw.Object_Types with
  Pure,
  Always_Terminates
is

   First_Heap_Type : constant := 2;

   subtype Join_Base is Big range -First_Heap_Type .. U32_Last;

   type Join is record
      Resolvable : Boolean;
      Base       : Join_Base;
      Pool       : Type_Pool_Row;
   end record;

   function Type_Join (Sections : Section_Table; Pools : Pool_Table; Heap_Types : Heap_Types_Table) return Join;

   function Resolve (J : Join; Words : Word_Table; Idx : U32) return U32;

   function Informative (O : Object_Row) return Boolean;

   procedure Set_Types
     (Objects : in out Object_Row_Array;
      Work    : Work_Array;
      Count   : Big;
      J       : Join;
      Words   : Word_Table;
      Types   : Type_Table)
   with
     Pre => Objects'First = 0 and then Work'First = 0 and then Count in 0 .. Objects'Length
       and then Work'Length = Objects'Length;

   procedure Follow_Dco
     (Objects : in out Object_Row_Array;
      Work    : Work_Array;
      Stop    : Big;
      Key     : Keys;
      Order   : Words;
      Count   : Big)
   with
     Pre => Objects'First = 0 and then Work'First = 0 and then Work'Length = Objects'Length
       and then Count in 0 .. Objects'Length and then Stop in 0 .. Count and then Ready (Key, Order, Count);

   procedure Produced (Objects : in out Object_Row_Array; Work : Work_Array; Count : Big) with
     Pre => Objects'First = 0 and then Work'First = 0 and then Work'Length = Objects'Length
       and then Count in 0 .. Objects'Length;

   procedure Targets (Refs : in out Reference_Row_Array; Ref_Count : Big; Key : Keys; Order : Words; Count : Big)
   with
     Pre => Refs'First = 0 and then Ref_Count in 0 .. Refs'Length and then Ready (Key, Order, Count);

end Lw.Object_Types;
