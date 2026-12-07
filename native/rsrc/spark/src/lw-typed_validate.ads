with Lw.Rows;  use Lw.Rows;
with Lw.Rules; use Lw.Rules;
with Lw.Types; use Lw.Types;
with Lw.Maps;  use Lw.Maps;

package Lw.Typed_Validate with
  Pure,
  Always_Terminates
is

   procedure Check
     (Sections   : Section_Array;
      Deviations : Deviation_Array;
      Type_Rows  : Type_Array;
      Word_Rows  : Word_Array;
      Text_Rows  : Text_Array;
      Pools      : Pool_Array;
      Maps       : Map_Array;
      Entry_Rows : Entry_Array;
      Heap_Types : Heap_Types_Array;
      Pool       : Byte_Array;
      Owned      : in out Byte_Array;
      Type_Dev   : in out U32_Array;
      Refused    : out Boolean;
      Why        : out Refusal) with
     Pre => Sections'First = 0 and then Deviations'First = 0 and then Type_Rows'First = 0 and then Word_Rows'First = 0
       and then Text_Rows'First = 0 and then Pools'First = 0 and then Maps'First = 0 and then Entry_Rows'First = 0
       and then Heap_Types'First = 0 and then Pool'First = 0 and then Owned'First = 0 and then Type_Dev'First = 0;

end Lw.Typed_Validate;
