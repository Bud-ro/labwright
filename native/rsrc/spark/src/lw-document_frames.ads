with Lw.Rows;             use Lw.Rows;
with Lw.Container_Spec;   use Lw.Container_Spec;
with Lw.Container_Frames; use Lw.Container_Frames;
with Lw.Document_Spec;    use Lw.Document_Spec;

package Lw.Document_Frames with
  Pure,
  Ghost,
  Always_Terminates
is

   procedure Body_Below
     (Sections : Section_Table;
      Heaps    : Heap_Table;
      Records  : Record_Table;
      Items    : Item_Table;
      Opaques  : Opaque_Table;
      Devs     : Deviation_Table;
      Pool     : Bytes;
      Ext      : Bytes;
      Ext_At   : Words;
      Ext_Len  : Words;
      Heap_Dev : Words;
      SR       : Words;
      Payloads : Words;
      R        : Big;
      P        : Big;
      B1       : Bytes;
      B2       : Bytes)
   with
     Pre  => R in Sections'Range and then R in Ext_At'Range and then R in Ext_Len'Range and then R in SR'Range
       and then R in Payloads'Range
       and then Body_Image
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, SR, Payloads, R,
                   B1)
       and then End_Of (SR, Payloads, R) <= P and then Below (B1, B2, P),
     Post => Body_Image
               (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, SR, Payloads, R, B2);

   function Bodies_Upto
     (Sections : Section_Table;
      Heaps    : Heap_Table;
      Records  : Record_Table;
      Items    : Item_Table;
      Opaques  : Opaque_Table;
      Devs     : Deviation_Table;
      Pool     : Bytes;
      Ext      : Bytes;
      Ext_At   : Words;
      Ext_Len  : Words;
      Heap_Dev : Words;
      Order    : Words;
      Gap      : Words;
      SR       : Words;
      Payloads : Words;
      K        : Big;
      P        : Big;
      B        : Bytes) return Boolean
   is
     (K in 0 .. Sections'Length
      and then (for all J in 0 .. K - 1 =>
                  Section_End (Devs, Gap, SR, Payloads, Big (Order (J))) <= P
                  and then Body_Image
                             (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, SR,
                              Payloads, Big (Order (J)), B)))
   with
     Pre => Data_Ready (Sections, Order, Gap, SR, Payloads) and then Sections'Length <= Ext_At'Length
       and then Sections'Length <= Ext_Len'Length;

   procedure Bodies_Below
     (Sections : Section_Table;
      Heaps    : Heap_Table;
      Records  : Record_Table;
      Items    : Item_Table;
      Opaques  : Opaque_Table;
      Devs     : Deviation_Table;
      Pool     : Bytes;
      Ext      : Bytes;
      Ext_At   : Words;
      Ext_Len  : Words;
      Heap_Dev : Words;
      Order    : Words;
      Gap      : Words;
      SR       : Words;
      Payloads : Words;
      K        : Big;
      P        : Big;
      B1       : Bytes;
      B2       : Bytes)
   with
     Pre  => Data_Ready (Sections, Order, Gap, SR, Payloads) and then Sections'Length <= Ext_At'Length
       and then Sections'Length <= Ext_Len'Length
       and then Bodies_Upto
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Order, Gap, SR,
                   Payloads, K, P, B1)
       and then Below (B1, B2, P),
     Post => Bodies_Upto
               (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Order, Gap, SR,
                Payloads, K, P, B2);

   procedure Bodies_Snoc
     (Sections : Section_Table;
      Heaps    : Heap_Table;
      Records  : Record_Table;
      Items    : Item_Table;
      Opaques  : Opaque_Table;
      Devs     : Deviation_Table;
      Pool     : Bytes;
      Ext      : Bytes;
      Ext_At   : Words;
      Ext_Len  : Words;
      Heap_Dev : Words;
      Order    : Words;
      Gap      : Words;
      SR       : Words;
      Payloads : Words;
      K        : Big;
      P        : Big;
      Q        : Big;
      B        : Bytes)
   with
     Pre  => Data_Ready (Sections, Order, Gap, SR, Payloads) and then Sections'Length <= Ext_At'Length
       and then Sections'Length <= Ext_Len'Length and then K in 0 .. Big (Sections'Length) - 1 and then P <= Q
       and then Bodies_Upto
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Order, Gap, SR,
                   Payloads, K, P, B)
       and then Section_End (Devs, Gap, SR, Payloads, Big (Order (K))) <= Q
       and then Body_Image
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, SR, Payloads,
                   Big (Order (K)), B),
     Post => Bodies_Upto
               (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Order, Gap, SR,
                Payloads, K + 1, Q, B);

   procedure Data_Snoc
     (Sections : Section_Table;
      Devs     : Deviation_Table;
      Pool     : Bytes;
      Order    : Words;
      Gap      : Words;
      SR       : Words;
      Lens     : Words;
      K        : Big;
      P        : Big;
      Q        : Big;
      B        : Bytes)
   with
     Pre  => Data_Ready (Sections, Order, Gap, SR, Lens) and then K in 0 .. Big (Sections'Length) - 1 and then P <= Q
       and then Data_Upto (Sections, Devs, Pool, Order, Gap, SR, Lens, K, P, B)
       and then Section_End (Devs, Gap, SR, Lens, Big (Order (K))) <= Q
       and then Section_Image (Devs, Pool, Gap, SR, Lens, Big (Order (K)), B),
     Post => Data_Upto (Sections, Devs, Pool, Order, Gap, SR, Lens, K + 1, Q, B);

   procedure Bodies_Whole
     (Sections : Section_Table;
      Heaps    : Heap_Table;
      Records  : Record_Table;
      Items    : Item_Table;
      Opaques  : Opaque_Table;
      Devs     : Deviation_Table;
      Pool     : Bytes;
      Ext      : Bytes;
      Ext_At   : Words;
      Ext_Len  : Words;
      Heap_Dev : Words;
      Order    : Words;
      Gap      : Words;
      SR       : Words;
      Payloads : Words;
      P        : Big;
      B        : Bytes)
   with
     Pre  => Data_Ready (Sections, Order, Gap, SR, Payloads) and then Sections'Length <= Ext_At'Length
       and then Sections'Length <= Ext_Len'Length
       and then Bodies_Upto
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Order, Gap, SR,
                   Payloads, Sections'Length, P, B),
     Post => (for all R in Sections'Range =>
                Body_Image
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, SR, Payloads,
                   R, B));

   procedure Data_Whole
     (Sections : Section_Table;
      Devs     : Deviation_Table;
      Pool     : Bytes;
      Order    : Words;
      Gap      : Words;
      SR       : Words;
      Lens     : Words;
      P        : Big;
      B        : Bytes)
   with
     Pre  => Data_Ready (Sections, Order, Gap, SR, Lens)
       and then Data_Upto (Sections, Devs, Pool, Order, Gap, SR, Lens, Sections'Length, P, B),
     Post => Data_Image (Sections, Devs, Pool, Order, Gap, SR, Lens, B);

end Lw.Document_Frames;
