with Lw.Rows;  use Lw.Rows;
with Lw.Build; use Lw.Build;

package Lw.Heap_Frame with
  Pure,
  Always_Terminates
is

   procedure Frame
     (Content         : Bytes;
      Section         : U32;
      Heap_Index      : U32;
      Records         : in out Record_Table;
      Record_Count    : in out Length;
      Items           : in out Item_Table;
      Item_Count      : in out Length;
      Pool            : in out Bytes;
      Pool_Len        : in out Length;
      Deviations      : in out Deviation_Table;
      Deviation_Count : in out Length;
      Scopes          : in out Words;
      Heap            : out Heap_Row;
      Fault           : out Fault_Row;
      Faulted         : out Boolean;
      State           : in out Status)
   with
     Pre  => Content'Length >= 4 and then Record_Count <= Records'Length and then Item_Count <= Items'Length
       and then Pool_Len <= Pool'Length and then Deviation_Count <= Deviations'Length,
     Post => Record_Count <= Records'Length and then Item_Count <= Items'Length and then Pool_Len <= Pool'Length
       and then Deviation_Count <= Deviations'Length;

end Lw.Heap_Frame;
