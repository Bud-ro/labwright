with Lw.Rows;  use Lw.Rows;
with Lw.Rules; use Lw.Rules;

package Lw.Validate with
  Pure,
  Always_Terminates
is

   procedure Check
     (File_Count   : Big;
      Inner_Count  : Big;
      Sections     : Section_Array;
      Opaques      : Opaque_Array;
      Deviations   : Deviation_Array;
      Heaps        : Heap_Array;
      Records      : Record_Array;
      Items        : Item_Array;
      Type_Count   : Big;
      Link_Lists   : Big;
      Pool         : Byte_Array;
      Order        : in out U32_Array;
      Key          : in out U64_Array;
      Tag_Dup      : in out Byte_Array;
      Data_Seen    : in out Byte_Array;
      Name_Seen    : in out Byte_Array;
      Heap_Owned   : in out Byte_Array;
      Opaque_Owned : in out Byte_Array;
      Dev_Dup      : in out Byte_Array;
      Stack        : in out U32_Array;
      Refused      : out Boolean;
      Why          : out Refusal) with
     Pre => Sections'First = 0 and then Deviations'First = 0 and then Heaps'First = 0 and then Records'First = 0
       and then Items'First = 0 and then Pool'First = 0 and then Order'First = 0 and then Key'First = 0
       and then Tag_Dup'First = 0 and then Data_Seen'First = 0 and then Name_Seen'First = 0
       and then Heap_Owned'First = 0 and then Opaque_Owned'First = 0 and then Dev_Dup'First = 0
       and then Stack'First = 0;

end Lw.Validate;
