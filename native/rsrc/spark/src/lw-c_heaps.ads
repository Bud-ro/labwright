with Lw.Rows;       use Lw.Rows;
with Lw.Build;      use Lw.Build;
with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Typed;      use Lw.Typed;

package Lw.C_Heaps with
  Pure,
  Always_Terminates
is

   procedure Bound (C_Heaps : C_Heap_Row_Array; Rows, Bytes, Widest : out Big) with
     Pre  => C_Heaps'First = 0,
     Post => Rows >= 0 and then Bytes >= 0 and then Widest >= 0;

   procedure Frame_All
     (C_Heaps : in out C_Heap_Row_Array; Pool : in out Byte_Array; Pool_Len : in out Length;
      Records : in out Record_Array; Record_Count : in out Length; Items : in out Item_Array;
      Item_Count : in out Length; Scopes : in out U32_Array; Content : in out Byte_Array; Faults : in out Fault_Array;
      Fault_Count : in out Length; State : in out Status)
   with
     Pre  => C_Heaps'First = 0 and then Pool'First = 0 and then Records'First = 0 and then Items'First = 0
       and then Scopes'First = 0 and then Content'First = 0 and then Faults'First = 0
       and then Pool_Len <= Pool'Length and then Record_Count <= Records'Length and then Item_Count <= Items'Length
       and then Fault_Count <= Faults'Length,
     Post => Pool_Len <= Pool'Length and then Record_Count <= Records'Length and then Item_Count <= Items'Length
       and then Fault_Count <= Faults'Length;

end Lw.C_Heaps;
