with Lw.Rows;        use Lw.Rows;
with Lw.Maps;        use Lw.Maps;
with Lw.Types;       use Lw.Types;
with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Object_Work; use Lw.Object_Work;

package Lw.Objects with
  Pure,
  Always_Terminates
is

   procedure Compute
     (Sections     : Section_Array;
      Heaps        : Heap_Array;
      Records      : Record_Array;
      Pool         : Byte_Array;
      Words        : Word_Array;
      Types        : Type_Array;
      Pools        : Pool_Array;
      Heap_Types   : Heap_Types_Array;
      Classes      : Class_Row_Array;
      Objects      : in out Object_Row_Array;
      Work         : in out Work_Array;
      Refs         : in out Reference_Row_Array;
      Scopes       : in out Scope_Array;
      Key          : in out U64_Array;
      Order        : in out U32_Array;
      Object_Count : out Big;
      Ref_Count    : out Big;
      Ok           : out Boolean)
   with
     Pre  => Heaps'First = 0 and then Records'First = 0 and then Pool'First = 0 and then Words'First = 0
       and then Types'First = 0 and then Pools'First = 0 and then Heap_Types'First = 0 and then Classes'First = 0
       and then Key'First = 0
       and then Order'First = 0 and then Objects'First = 0 and then Work'First = 0 and then Refs'First = 0
       and then Scopes'First = 0
       and then Work'Length = Objects'Length and then Key'Length >= Objects'Length
       and then Order'Length >= Objects'Length,
     Post => Object_Count in 0 .. Objects'Length and then Ref_Count in 0 .. Refs'Length;

end Lw.Objects;
