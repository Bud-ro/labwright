with Lw.Rows;        use Lw.Rows;
with Lw.Octets;      use Lw.Octets;
with Lw.Heap_Stream; use Lw.Heap_Stream;

package Lw.Heap_Frames with
  Pure,
  Ghost,
  Always_Terminates
is

   procedure Heap_Bytes
     (Records    : Record_Table;
      First      : Big;
      Last       : Big;
      Items      : Item_Table;
      Pool       : Bytes;
      Has_Length : Boolean;
      Length_Dev : Span;
      Tail       : Span;
      B1         : Bytes;
      B2         : Bytes;
      Base       : Big;
      Len        : Big)
   with
     Pre  => Heap_Encodes (Records, First, Last, Items, Pool, Has_Length, Length_Dev, Tail, B1, Base, Len)
       and then Fits (B2'Length, Base, Len) and then Same (B1, Base, B2, Base, Len),
     Post => Heap_Encodes (Records, First, Last, Items, Pool, Has_Length, Length_Dev, Tail, B2, Base, Len);

end Lw.Heap_Frames;
