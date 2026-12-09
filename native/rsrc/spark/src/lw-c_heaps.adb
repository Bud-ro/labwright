with Lw.Octets;      use Lw.Octets;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Heap_Frame;

package body Lw.C_Heaps is

   Cap : constant := 2 ** 40;

   procedure Bound (C_Heaps : C_Heap_Row_Array; Rows, Bytes, Widest : out Big) is
      Len : Big;
   begin
      Rows := 0;
      Bytes := 0;
      Widest := 0;
      for H in C_Heaps'Range loop
         pragma Loop_Invariant (Rows in 0 .. Cap and then Bytes in 0 .. Cap and then Widest in 0 .. Cap);
         Len := Big (C_Heaps (H).Tail.Len) + Length_Word;
         Rows := Big'Min (Rows + Len / 2 + 1, Cap);
         Bytes := Big'Min (Bytes + 2 * Len, Cap);
         Widest := Big'Max (Widest, Len);
      end loop;
   end Bound;

   procedure Frame_All
     (C_Heaps : in out C_Heap_Row_Array; Pool : in out Byte_Array; Pool_Len : in out Length;
      Records : in out Record_Array; Record_Count : in out Length; Items : in out Item_Array;
      Item_Count : in out Length; Scopes : in out U32_Array; Content : in out Byte_Array; Faults : in out Fault_Array;
      Fault_Count : in out Length; State : in out Status)
   is
      Stream    : Span;
      Len       : Big;
      Devs      : Deviation_Array (0 .. 0) := [(Rule => 0, Table => 0, Row => 0, Content => Empty)];
      Dev_Count : Length := 0;
      Heap      : Heap_Row;
      Fault     : Fault_Row;
      Faulted   : Boolean;
   begin
      for H in C_Heaps'Range loop
         pragma Loop_Invariant (Pool_Len <= Pool'Length and then Record_Count <= Records'Length
                                and then Item_Count <= Items'Length and then Fault_Count <= Faults'Length
                                and then Dev_Count <= Devs'Length);
         exit when State /= Ok;
         Stream := C_Heaps (H).Tail;
         Len := Big (Stream.Len);
         if not Fits (Pool_Len, Big (Stream.First), Len) or else Len > Content'Length - Length_Word
           or else Len > U32_Last - Length_Word
         then
            State := No_Room;
            return;
         end if;
         Put_Be32 (Content, 0, Stream.Len);
         Copy (Pool, Big (Stream.First), Content, Length_Word, Len);
         Lw.Heap_Frame.Frame
           (Content (0 .. Length_Word + Len - 1), C_Encoding, C_Heaps (H).Section, U32 (H), Records, Record_Count,
            Items, Item_Count, Pool, Pool_Len, Devs, Dev_Count, Scopes, Heap, Fault, Faulted, State);
         exit when State /= Ok;
         C_Heaps (H).Records_First := Heap.Records_First;
         C_Heaps (H).Records_Count := Heap.Records_Count;
         C_Heaps (H).Tail := Heap.Tail;
         if Faulted then
            if Fault_Count >= Faults'Length then
               State := No_Room;
               return;
            end if;
            Faults (Fault_Count) := Fault;
            Fault_Count := Fault_Count + 1;
         end if;
      end loop;
   end Frame_All;

end Lw.C_Heaps;
