with Lw.Rows;  use Lw.Rows;
with Lw.Build; use Lw.Build;
with Lw.Rules; use Lw.Rules;
with Lw.Heap_Stream; use Lw.Heap_Stream;

package Lw.Heap_Frame with
  Pure,
  Always_Terminates
is

   procedure Frame
     (Content         : Byte_Array;
      Section         : U32;
      Heap_Index      : U32;
      Records         : in out Record_Array;
      Record_Count    : in out Length;
      Items           : in out Item_Array;
      Item_Count      : in out Length;
      Pool            : in out Byte_Array;
      Pool_Len        : in out Length;
      Deviations      : in out Deviation_Array;
      Deviation_Count : in out Length;
      Scopes          : in out U32_Array;
      Heap            : out Heap_Row;
      Fault           : out Fault_Row;
      Faulted         : out Boolean;
      State           : in out Status)
   with
     Pre  => Content'First = 0 and then Records'First = 0 and then Items'First = 0 and then Pool'First = 0
       and then Deviations'First = 0 and then Scopes'First = 0 and then Content'Length >= 4
       and then Content'Length <= U32_Last and then Record_Count <= Records'Length and then Item_Count <= Items'Length
       and then Pool_Len <= Pool'Length and then Deviation_Count <= Deviations'Length,
     Post => Record_Count <= Records'Length and then Item_Count <= Items'Length and then Pool_Len <= Pool'Length
       and then Deviation_Count <= Deviations'Length
       and then (if State = Ok then
                   Heap.Section = Section and then Big (Heap.Records_First) = Record_Count'Old
                   and then Big (Heap.Records_First) + Big (Heap.Records_Count) = Record_Count
                   and then Deviation_Count in Deviation_Count'Old .. Deviation_Count'Old + 1
                   and then (for all X in 0 .. Deviation_Count'Old - 1 => Deviations (X) = Deviations'Old (X))
                   and then Pool_Len >= Pool_Len'Old
                   and then (for all X in 0 .. Pool_Len'Old - 1 => Pool (X) = Pool'Old (X))
                   and then (if Deviation_Count > Deviation_Count'Old then
                               Deviations (Deviation_Count'Old).Rule = Code (Heap_Length)
                               and then Deviations (Deviation_Count'Old).Row = Heap_Index)
                   and then Heap_Encodes
                              (Records, Record_Count'Old, Record_Count, Items, Pool,
                               Deviation_Count > Deviation_Count'Old,
                               (if Deviation_Count > Deviation_Count'Old then Deviations (Deviation_Count'Old).Content
                                else Empty),
                               Heap.Tail, Content, 0, Content'Length));

end Lw.Heap_Frame;
