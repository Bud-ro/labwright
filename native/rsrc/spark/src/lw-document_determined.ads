with Lw.Rows;           use Lw.Rows;
with Lw.Octets;         use Lw.Octets;
with Lw.Container_Spec; use Lw.Container_Spec;
with Lw.Document_Spec;  use Lw.Document_Spec;

package Lw.Document_Determined with
  Pure,
  Ghost,
  Always_Terminates
is

   function Typed_Agree
     (Sections : Section_Table; Ext_Len : Words; SR1 : Words; Lens1 : Words; B1 : Bytes; SR2 : Words; Lens2 : Words;
      B2       : Bytes) return Boolean
   is
     (Sections'Length <= Ext_Len'Length and then Sections'Length <= SR1'Length
      and then Sections'Length <= Lens1'Length and then Sections'Length <= SR2'Length
      and then Sections'Length <= Lens2'Length
      and then (for all R in Sections'Range =>
                  (if Ext_Len (R) = None and then Is_Typed (Sections (R).Body_Table) then
                     Lens1 (R) = Lens2 (R)
                     and then Fits (B1'Length, Slot (SR1, R), Big (Lens1 (R)))
                     and then Fits (B2'Length, Slot (SR2, R), Big (Lens1 (R)))
                     and then Same (B1, Slot (SR1, R), B2, Slot (SR2, R), Big (Lens1 (R))))));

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
   with
     Pre  => R in Sections'Range and then Typed_Agree (Sections, Ext_Len, SR1, Lens1, B1, SR2, Lens2, B2)
       and then Sections'Length <= Ext_At'Length
       and then Body_Image
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev1, SR1, Lens1, R,
                   B1)
       and then Body_Image
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev2, SR2, Lens2, R,
                   B2)
       and then (for all H in Heaps'Range => (if H < Heap_Dev1'Length and then H < Heap_Dev2'Length then
                                                Heap_Dev1 (H) = Heap_Dev2 (H))),
     Post => Lens1 (R) = Lens2 (R) and then Fits (B1'Length, Slot (SR1, R), Big (Lens1 (R)))
       and then Fits (B2'Length, Slot (SR2, R), Big (Lens1 (R)))
       and then Same (B1, Slot (SR1, R), B2, Slot (SR2, R), Big (Lens1 (R)));

   function Bodies_Agree
     (Sections : Section_Table; SR1 : Words; Lens1 : Words; B1 : Bytes; SR2 : Words; Lens2 : Words; B2 : Bytes)
     return Boolean
   is
     (Sections'Length <= SR1'Length and then Sections'Length <= Lens1'Length and then Sections'Length <= SR2'Length
      and then Sections'Length <= Lens2'Length
      and then (for all R in Sections'Range =>
                  Lens1 (R) = Lens2 (R) and then Fits (B1'Length, Slot (SR1, R), Big (Lens1 (R)))
                  and then Fits (B2'Length, Slot (SR2, R), Big (Lens1 (R)))
                  and then Same (B1, Slot (SR1, R), B2, Slot (SR2, R), Big (Lens1 (R)))));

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
   with
     Pre  => Bodies_Encode
               (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev1, SR1, Lens1, B1)
       and then Bodies_Encode
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev2, SR2, Lens2, B2)
       and then Typed_Agree (Sections, Ext_Len, SR1, Lens1, B1, SR2, Lens2, B2),
     Post => Bodies_Agree (Sections, SR1, Lens1, B1, SR2, Lens2, B2);

   procedure Sources_At
     (Sections : Section_Table; SR1 : Words; Lens1 : Words; B1 : Bytes; SR2 : Words; Lens2 : Words; B2 : Bytes;
      Src_At   : in out Words)
   with
     Pre  => Bodies_Agree (Sections, SR1, Lens1, B1, SR2, Lens2, B2) and then Src_At'Length = Sections'Length
       and then (for all R in Sections'Range => SR1 (R) = SR2 (R)),
     Post => Bodies_At (Sections, SR1, Lens1, B1, Src_At, B1) and then Bodies_At (Sections, SR2, Lens2, B1, Src_At, B2);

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
   with
     Pre  => Container_Encodes
               (File, Sections, Devs, Pool, Files1, Gap1, W8_1, W16_1, Order1, By_Name1, Firsts1, SR1, Lens1, Off1, F1,
                B1)
       and then Bodies_Encode
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev1, SR1, Lens1, B1)
       and then Container_Encodes
                  (File, Sections, Devs, Pool, Files2, Gap2, W8_2, W16_2, Order2, By_Name2, Firsts2, SR2, Lens2, Off2,
                   F2, B2)
       and then Bodies_Encode
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev2, SR2, Lens2, B2)
       and then Typed_Agree (Sections, Ext_Len, SR1, Lens1, B1, SR2, Lens2, B2),
     Post => B1 = B2;

end Lw.Document_Determined;
