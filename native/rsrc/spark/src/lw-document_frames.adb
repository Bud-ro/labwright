with Lw.Octets;      use Lw.Octets;
with Lw.Heap_Frames; use Lw.Heap_Frames;

package body Lw.Document_Frames is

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
   is
      pragma Unreferenced (P);
      Head : constant Big := Big (Sections (R).Head);
   begin
      if Ext_Len (R) /= None then
         pragma Assert (Same (B2, Slot (SR, R), Ext, Big (Ext_At (R)), Big (Ext_Len (R))));
      elsif Sections (R).Body_Table /= Code (T_Heap) and then not Is_Typed (Sections (R).Body_Table) then
         pragma Assert
           (Same (B2, Slot (SR, R), Pool, Big (Opaques (Head).Content.First), Big (Payloads (R))));
      elsif Sections (R).Body_Table = Code (T_Heap) then
         pragma Assert (Same (B1, Slot (SR, R), B2, Slot (SR, R), Big (Payloads (R))));
         Heap_Bytes
           (Records, Big (Heaps (Head).Records_First),
            Big (Heaps (Head).Records_First) + Big (Heaps (Head).Records_Count), Items, Pool, Heap_Dev (Head) /= None,
            Dev_Span (Devs, Heap_Dev (Head)), Heaps (Head).Tail, B1, B2, Slot (SR, R), Big (Payloads (R)));
      end if;
   end Body_Below;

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
   is
   begin
      for J in 0 .. K - 1 loop
         pragma Assert (End_Of (SR, Payloads, Big (Order (J))) <= Section_End (Devs, Gap, SR, Payloads, Big (Order (J))));
         Body_Below
           (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, SR, Payloads,
            Big (Order (J)), P, B1, B2);
         pragma Loop_Invariant
           (for all I in 0 .. J =>
              Body_Image
                (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, SR, Payloads,
                 Big (Order (I)), B2));
      end loop;
   end Bodies_Below;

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
   is null;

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
   is null;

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
   is
      pragma Unreferenced (Gap, P);
   begin
      for R in Sections'Range loop
         pragma Assert (Big (Order (Big (Sections (R).Data_Order))) = R);
         pragma Assert
           (Body_Image
              (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, SR, Payloads,
               Big (Order (Big (Sections (R).Data_Order))), B));
         pragma Loop_Invariant
           (for all Q in 0 .. R =>
              Body_Image
                (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, SR, Payloads, Q,
                 B));
      end loop;
   end Bodies_Whole;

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
   is null;

end Lw.Document_Frames;
