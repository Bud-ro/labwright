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
     (Sections : Section_Array;
      Heaps    : Heap_Array;
      Records  : Record_Array;
      Items    : Item_Array;
      Opaques  : Opaque_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Ext      : Byte_Array;
      Ext_At   : U32_Array;
      Ext_Len  : U32_Array;
      Heap_Dev : U32_Array;
      SR       : U32_Array;
      Payloads : U32_Array;
      R        : Big;
      P        : Big;
      B1       : Byte_Array;
      B2       : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Heaps'First = 0 and then Records'First = 0 and then Items'First = 0
       and then Opaques'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Ext'First = 0
       and then Ext_At'First = 0 and then Ext_Len'First = 0 and then Heap_Dev'First = 0 and then SR'First = 0
       and then Payloads'First = 0 and then B1'First = 0 and then B2'First = 0 and then R in Sections'Range
       and then R in Ext_At'Range and then R in Ext_Len'Range and then R in SR'Range
       and then R in Payloads'Range
       and then Body_Image
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, SR, Payloads, R,
                   B1)
       and then End_Of (SR, Payloads, R) <= P and then Below (B1, B2, P),
     Post => Body_Image
               (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, SR, Payloads, R, B2);

   function Bodies_Upto
     (Sections : Section_Array;
      Heaps    : Heap_Array;
      Records  : Record_Array;
      Items    : Item_Array;
      Opaques  : Opaque_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Ext      : Byte_Array;
      Ext_At   : U32_Array;
      Ext_Len  : U32_Array;
      Heap_Dev : U32_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Payloads : U32_Array;
      K        : Big;
      P        : Big;
      B        : Byte_Array) return Boolean
   is
     (Sections'First = 0 and then Heaps'First = 0 and then Records'First = 0 and then Items'First = 0
       and then Opaques'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Ext'First = 0
       and then Ext_At'First = 0 and then Ext_Len'First = 0 and then Heap_Dev'First = 0 and then Order'First = 0
       and then Gap'First = 0 and then SR'First = 0 and then Payloads'First = 0 and then B'First = 0
       and then K in 0 .. Sections'Length
      and then (for all J in 0 .. K - 1 =>
                  Section_End (Devs, Gap, SR, Payloads, Big (Order (J))) <= P
                  and then Body_Image
                             (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, SR,
                              Payloads, Big (Order (J)), B)))
   with
     Pre => Data_Ready (Sections, Order, Gap, SR, Payloads) and then Sections'Length <= Ext_At'Length
       and then Sections'Length <= Ext_Len'Length;

   procedure Bodies_Below
     (Sections : Section_Array;
      Heaps    : Heap_Array;
      Records  : Record_Array;
      Items    : Item_Array;
      Opaques  : Opaque_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Ext      : Byte_Array;
      Ext_At   : U32_Array;
      Ext_Len  : U32_Array;
      Heap_Dev : U32_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Payloads : U32_Array;
      K        : Big;
      P        : Big;
      B1       : Byte_Array;
      B2       : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Heaps'First = 0 and then Records'First = 0 and then Items'First = 0
       and then Opaques'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Ext'First = 0
       and then Ext_At'First = 0 and then Ext_Len'First = 0 and then Heap_Dev'First = 0 and then Order'First = 0
       and then Gap'First = 0 and then SR'First = 0 and then Payloads'First = 0 and then B1'First = 0
       and then B2'First = 0 and then Data_Ready (Sections, Order, Gap, SR, Payloads)
       and then Sections'Length <= Ext_At'Length
       and then Sections'Length <= Ext_Len'Length
       and then Bodies_Upto
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Order, Gap, SR,
                   Payloads, K, P, B1)
       and then Below (B1, B2, P),
     Post => Bodies_Upto
               (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Order, Gap, SR,
                Payloads, K, P, B2);

   procedure Bodies_Snoc
     (Sections : Section_Array;
      Heaps    : Heap_Array;
      Records  : Record_Array;
      Items    : Item_Array;
      Opaques  : Opaque_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Ext      : Byte_Array;
      Ext_At   : U32_Array;
      Ext_Len  : U32_Array;
      Heap_Dev : U32_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Payloads : U32_Array;
      K        : Big;
      P        : Big;
      Q        : Big;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Heaps'First = 0 and then Records'First = 0 and then Items'First = 0
       and then Opaques'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Ext'First = 0
       and then Ext_At'First = 0 and then Ext_Len'First = 0 and then Heap_Dev'First = 0 and then Order'First = 0
       and then Gap'First = 0 and then SR'First = 0 and then Payloads'First = 0 and then B'First = 0
       and then Data_Ready (Sections, Order, Gap, SR, Payloads) and then Sections'Length <= Ext_At'Length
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
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      K        : Big;
      P        : Big;
      Q        : Big;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Order'First = 0
       and then Gap'First = 0 and then SR'First = 0 and then Lens'First = 0 and then B'First = 0
       and then Data_Ready (Sections, Order, Gap, SR, Lens) and then K in 0 .. Big (Sections'Length) - 1
       and then P <= Q
       and then Data_Upto (Sections, Devs, Pool, Order, Gap, SR, Lens, K, P, B)
       and then Section_End (Devs, Gap, SR, Lens, Big (Order (K))) <= Q
       and then Section_Image (Devs, Pool, Gap, SR, Lens, Big (Order (K)), B),
     Post => Data_Upto (Sections, Devs, Pool, Order, Gap, SR, Lens, K + 1, Q, B);

   procedure Bodies_Whole
     (Sections : Section_Array;
      Heaps    : Heap_Array;
      Records  : Record_Array;
      Items    : Item_Array;
      Opaques  : Opaque_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Ext      : Byte_Array;
      Ext_At   : U32_Array;
      Ext_Len  : U32_Array;
      Heap_Dev : U32_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Payloads : U32_Array;
      P        : Big;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Heaps'First = 0 and then Records'First = 0 and then Items'First = 0
       and then Opaques'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Ext'First = 0
       and then Ext_At'First = 0 and then Ext_Len'First = 0 and then Heap_Dev'First = 0 and then Order'First = 0
       and then SR'First = 0 and then Payloads'First = 0 and then B'First = 0
       and then Data_Ready (Sections, Order, Gap, SR, Payloads) and then Sections'Length <= Ext_At'Length
       and then Sections'Length <= Ext_Len'Length
       and then Bodies_Upto
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Order, Gap, SR,
                   Payloads, Sections'Length, P, B),
     Post => (for all R in Sections'Range =>
                Body_Image
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, SR, Payloads,
                   R, B));

   procedure Data_Whole
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      P        : Big;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Order'First = 0
       and then Gap'First = 0 and then SR'First = 0 and then Lens'First = 0 and then B'First = 0
       and then Data_Ready (Sections, Order, Gap, SR, Lens)
       and then Data_Upto (Sections, Devs, Pool, Order, Gap, SR, Lens, Sections'Length, P, B),
     Post => Data_Image (Sections, Devs, Pool, Order, Gap, SR, Lens, B);

end Lw.Document_Frames;
