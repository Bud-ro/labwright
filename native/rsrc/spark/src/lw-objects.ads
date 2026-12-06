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
     (Sections     : Section_Table;
      Heaps        : Heap_Table;
      Records      : Record_Table;
      Pool         : Bytes;
      Words        : Word_Table;
      Types        : Type_Table;
      Pools        : Pool_Table;
      Heap_Types   : Heap_Types_Table;
      Objects      : in out Object_Row_Array;
      Work         : in out Work_Array;
      Refs         : in out Reference_Row_Array;
      Scopes       : in out Scope_Array;
      Key          : in out Keys;
      Order        : in out Lw.Words;
      Object_Count : out Big;
      Ref_Count    : out Big;
      Ok           : out Boolean)
   with
     Pre  => Objects'First = 0 and then Work'First = 0 and then Refs'First = 0 and then Scopes'First = 0
       and then Work'Length = Objects'Length and then Key'Length >= Objects'Length
       and then Order'Length >= Objects'Length,
     Post => Object_Count in 0 .. Objects'Length and then Ref_Count in 0 .. Refs'Length;

end Lw.Objects;
