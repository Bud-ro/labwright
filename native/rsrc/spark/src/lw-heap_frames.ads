with Lw.Rows;        use Lw.Rows;
with Lw.Octets;      use Lw.Octets;
with Lw.Heap_Stream; use Lw.Heap_Stream;

package Lw.Heap_Frames with
  Pure,
  Ghost,
  Always_Terminates
is

   procedure Heap_Bytes
     (Records    : Record_Array;
      First      : Big;
      Last       : Big;
      Items      : Item_Array;
      Pool       : Byte_Array;
      Has_Length : Boolean;
      Length_Dev : Span;
      Tail       : Span;
      B1         : Byte_Array;
      B2         : Byte_Array;
      Base       : Big;
      Len        : Big)
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then B1'First = 0
       and then B2'First = 0
       and then Heap_Encodes (Records, First, Last, Items, Pool, Has_Length, Length_Dev, Tail, B1, Base, Len)
       and then Fits (B2'Length, Base, Len) and then Same (B1, Base, B2, Base, Len),
     Post => Heap_Encodes (Records, First, Last, Items, Pool, Has_Length, Length_Dev, Tail, B2, Base, Len);

end Lw.Heap_Frames;
