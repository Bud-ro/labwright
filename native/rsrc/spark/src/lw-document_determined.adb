with Lw.Rules;                use Lw.Rules;
with Lw.Heap_Determined;      use Lw.Heap_Determined;
with Lw.Container_Determined; use Lw.Container_Determined;

package body Lw.Document_Determined is

   procedure Body_Same
     (Sections  : Section_Table;
      Devs      : Deviation_Table;
      Pool      : Bytes;
      Heaps     : Heap_Table;
      Records   : Record_Table;
      Items     : Item_Table;
      Opaques   : Opaque_Table;
      Ext       : Bytes;
      Ext_At    : Words;
      Ext_Len   : Words;
      SR1       : Words;
      Lens1     : Words;
      Heap_Dev1 : Words;
      B1        : Bytes;
      SR2       : Words;
      Lens2     : Words;
      Heap_Dev2 : Words;
      B2        : Bytes;
      R         : Big)
   is
      pragma Unreferenced (Opaques, Ext, Ext_At);
      Head : constant Big := Big (Sections (R).Head);
   begin
      if Ext_Len (R) = None and then Sections (R).Body_Table = Code (T_Heap) then
         pragma Assert (Heap_Dev1 (Head) = Heap_Dev2 (Head));
         Lw.Heap_Determined.Heap_Determined
           (Records, Big (Heaps (Head).Records_First),
            Big (Heaps (Head).Records_First) + Big (Heaps (Head).Records_Count), Items, Pool, Heap_Dev1 (Head) /= None,
            Dev_Span (Devs, Heap_Dev1 (Head)), Heaps (Head).Tail, B1, Slot (SR1, R), Big (Lens1 (R)), B2,
            Slot (SR2, R), Big (Lens2 (R)));
      end if;
   end Body_Same;

   procedure Bodies_Same
     (Sections  : Section_Table;
      Devs      : Deviation_Table;
      Pool      : Bytes;
      Heaps     : Heap_Table;
      Records   : Record_Table;
      Items     : Item_Table;
      Opaques   : Opaque_Table;
      Ext       : Bytes;
      Ext_At    : Words;
      Ext_Len   : Words;
      SR1       : Words;
      Lens1     : Words;
      Heap_Dev1 : Words;
      B1        : Bytes;
      SR2       : Words;
      Lens2     : Words;
      Heap_Dev2 : Words;
      B2        : Bytes)
   is
   begin
      for H in Heaps'Range loop
         Match_Same (Devs, Heap_Length, H, Heap_Dev1 (H), Heap_Dev2 (H));
         pragma Loop_Invariant (for all G in 0 .. H => Heap_Dev1 (G) = Heap_Dev2 (G));
      end loop;
      for R in Sections'Range loop
         Body_Same
           (Sections, Devs, Pool, Heaps, Records, Items, Opaques, Ext, Ext_At, Ext_Len, SR1, Lens1, Heap_Dev1, B1, SR2,
            Lens2, Heap_Dev2, B2, R);
         pragma Loop_Invariant
           (for all Q in 0 .. R =>
              Lens1 (Q) = Lens2 (Q) and then Fits (B1'Length, Slot (SR1, Q), Big (Lens1 (Q)))
              and then Fits (B2'Length, Slot (SR2, Q), Big (Lens1 (Q))));
         pragma Loop_Invariant (for all Q in 0 .. R => Same (B1, Slot (SR1, Q), B2, Slot (SR2, Q), Big (Lens1 (Q))));
      end loop;
   end Bodies_Same;

   procedure Sources_At
     (Sections : Section_Table; SR1 : Words; Lens1 : Words; B1 : Bytes; SR2 : Words; Lens2 : Words; B2 : Bytes;
      Src_At   : in out Words)
   is
      pragma Unreferenced (Lens1, B1, SR2, Lens2, B2);
   begin
      for R in Sections'Range loop
         Src_At (R) := U32 (Slot (SR1, R));
         pragma Loop_Invariant (for all Q in 0 .. R => Big (Src_At (Q)) = Slot (SR1, Q));
      end loop;
   end Sources_At;

   procedure Document_Determined
     (File       : Rows.File_Row;
      Sections   : Section_Table;
      Devs       : Deviation_Table;
      Pool       : Bytes;
      Heaps      : Heap_Table;
      Records    : Record_Table;
      Items      : Item_Table;
      Opaques    : Opaque_Table;
      Ext        : Bytes;
      Ext_At     : Words;
      Ext_Len    : Words;
      Files1     : File_Devs;
      Gap1       : Words;
      W8_1       : Words;
      W16_1      : Words;
      Order1     : Words;
      By_Name1   : Words;
      Firsts1    : Words;
      SR1        : Words;
      Lens1      : Words;
      Off1       : Words;
      F1         : Frame;
      Heap_Dev1  : Words;
      B1         : Bytes;
      Files2     : File_Devs;
      Gap2       : Words;
      W8_2       : Words;
      W16_2      : Words;
      Order2     : Words;
      By_Name2   : Words;
      Firsts2    : Words;
      SR2        : Words;
      Lens2      : Words;
      Off2       : Words;
      F2         : Frame;
      Heap_Dev2  : Words;
      B2         : Bytes)
   is
      Src_At : Words (0 .. Big (Sections'Length) - 1) := [others => 0];
   begin
      Bodies_Same
        (Sections, Devs, Pool, Heaps, Records, Items, Opaques, Ext, Ext_At, Ext_Len, SR1, Lens1, Heap_Dev1, B1, SR2,
         Lens2, Heap_Dev2, B2);
      Layout_Same
        (Sections, Devs, Pool, Files1, Gap1, W8_1, W16_1, Order1, By_Name1, Firsts1, SR1, Lens1, Off1, F1, Files2, Gap2,
         W8_2, W16_2, Order2, By_Name2, Firsts2, SR2, Lens2, Off2, F2);
      Sources_At (Sections, SR1, Lens1, B1, SR2, Lens2, B2, Src_At);
      Lw.Container_Determined.Container_Determined
        (File, Sections, Devs, Pool, Files1, Gap1, W8_1, W16_1, Order1, By_Name1, Firsts1, SR1, Lens1, Off1, F1, B1,
         Files2, Gap2, W8_2, W16_2, Order2, By_Name2, Firsts2, SR2, Lens2, Off2, F2, B2, B1, Src_At);
   end Document_Determined;

end Lw.Document_Determined;
