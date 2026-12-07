with Lw.Octets;      use Lw.Octets;
with Lw.Heap_Frames; use Lw.Heap_Frames;

package body Lw.Document_Frames is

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
   is null;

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
   is null;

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
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      P        : Big;
      B        : Byte_Array)
   is null;

end Lw.Document_Frames;
