with Lw.Rows;  use Lw.Rows;
with Lw.Rules; use Lw.Rules;
with Lw.Types; use Lw.Types;
with Lw.Maps;  use Lw.Maps;

package Lw.Typed_Validate with
  Pure,
  Always_Terminates
is

   procedure Check
     (Sections   : Section_Table;
      Deviations : Deviation_Table;
      Type_Rows  : Type_Table;
      Word_Rows  : Word_Table;
      Text_Rows  : Text_Table;
      Pools      : Pool_Table;
      Maps       : Map_Table;
      Entry_Rows : Entry_Table;
      Heap_Types : Heap_Types_Table;
      Pool       : Bytes;
      Owned      : in out Bytes;
      Type_Dev   : in out Words;
      Refused    : out Boolean;
      Why        : out Refusal);

end Lw.Typed_Validate;
