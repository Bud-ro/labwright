with Lw.Rows;  use Lw.Rows;
with Lw.Rules; use Lw.Rules;

package Lw.Validate with
  Pure,
  Always_Terminates
is

   procedure Check
     (File_Count   : Big;
      Inner_Count  : Big;
      Sections     : Section_Table;
      Opaques      : Opaque_Table;
      Deviations   : Deviation_Table;
      Heaps        : Heap_Table;
      Records      : Record_Table;
      Items        : Item_Table;
      Type_Count   : Big;
      Link_Lists   : Big;
      Pool         : Bytes;
      Order        : in out Words;
      Key          : in out Keys;
      Tag_Dup      : in out Bytes;
      Data_Seen    : in out Bytes;
      Name_Seen    : in out Bytes;
      Heap_Owned   : in out Bytes;
      Opaque_Owned : in out Bytes;
      Dev_Dup      : in out Bytes;
      Stack        : in out Words;
      Refused      : out Boolean;
      Why          : out Refusal);

end Lw.Validate;
