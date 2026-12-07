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
     (Sections : Section_Array; Ext_Len : U32_Array; SR1 : U32_Array; Lens1 : U32_Array; B1 : Byte_Array; SR2 : U32_Array; Lens2 : U32_Array;
      B2       : Byte_Array) return Boolean
   is
     (Sections'First = 0 and then Ext_Len'First = 0 and then SR1'First = 0 and then Lens1'First = 0
       and then B1'First = 0 and then SR2'First = 0 and then Lens2'First = 0 and then B2'First = 0
       and then Sections'Length <= Ext_Len'Length and then Sections'Length <= SR1'Length
      and then Sections'Length <= Lens1'Length and then Sections'Length <= SR2'Length
      and then Sections'Length <= Lens2'Length
      and then (for all R in Sections'Range =>
                  (if Ext_Len (R) = None and then Is_Typed (Sections (R).Body_Table) then
                     Lens1 (R) = Lens2 (R)
                     and then Fits (B1'Length, Slot (SR1, R), Big (Lens1 (R)))
                     and then Fits (B2'Length, Slot (SR2, R), Big (Lens1 (R)))
                     and then Same (B1, Slot (SR1, R), B2, Slot (SR2, R), Big (Lens1 (R))))));

   procedure Body_Same
     (Sections  : Section_Array;
      Devs      : Deviation_Array;
      Pool      : Byte_Array;
      Heaps     : Heap_Array;
      Records   : Record_Array;
      Items     : Item_Array;
      Opaques   : Opaque_Array;
      Ext       : Byte_Array;
      Ext_At    : U32_Array;
      Ext_Len   : U32_Array;
      SR1       : U32_Array;
      Lens1     : U32_Array;
      Heap_Dev1 : U32_Array;
      B1        : Byte_Array;
      SR2       : U32_Array;
      Lens2     : U32_Array;
      Heap_Dev2 : U32_Array;
      B2        : Byte_Array;
      R         : Big)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Heaps'First = 0
       and then Records'First = 0 and then Items'First = 0 and then Opaques'First = 0 and then Ext'First = 0
       and then Ext_At'First = 0 and then Ext_Len'First = 0 and then SR1'First = 0 and then Lens1'First = 0
       and then Heap_Dev1'First = 0 and then B1'First = 0 and then SR2'First = 0 and then Lens2'First = 0
       and then Heap_Dev2'First = 0 and then B2'First = 0 and then R in Sections'Range
       and then Typed_Agree (Sections, Ext_Len, SR1, Lens1, B1, SR2, Lens2, B2)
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
     (Sections : Section_Array; SR1 : U32_Array; Lens1 : U32_Array; B1 : Byte_Array; SR2 : U32_Array; Lens2 : U32_Array; B2 : Byte_Array)
     return Boolean
   is
     (Sections'First = 0 and then SR1'First = 0 and then Lens1'First = 0 and then B1'First = 0 and then SR2'First = 0
       and then Lens2'First = 0 and then B2'First = 0 and then Sections'Length <= SR1'Length
       and then Sections'Length <= Lens1'Length and then Sections'Length <= SR2'Length
      and then Sections'Length <= Lens2'Length
      and then (for all R in Sections'Range =>
                  Lens1 (R) = Lens2 (R) and then Fits (B1'Length, Slot (SR1, R), Big (Lens1 (R)))
                  and then Fits (B2'Length, Slot (SR2, R), Big (Lens1 (R)))
                  and then Same (B1, Slot (SR1, R), B2, Slot (SR2, R), Big (Lens1 (R)))));

   procedure Bodies_Same
     (Sections  : Section_Array;
      Devs      : Deviation_Array;
      Pool      : Byte_Array;
      Heaps     : Heap_Array;
      Records   : Record_Array;
      Items     : Item_Array;
      Opaques   : Opaque_Array;
      Ext       : Byte_Array;
      Ext_At    : U32_Array;
      Ext_Len   : U32_Array;
      SR1       : U32_Array;
      Lens1     : U32_Array;
      Heap_Dev1 : U32_Array;
      B1        : Byte_Array;
      SR2       : U32_Array;
      Lens2     : U32_Array;
      Heap_Dev2 : U32_Array;
      B2        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Heaps'First = 0
       and then Records'First = 0 and then Items'First = 0 and then Opaques'First = 0 and then Ext'First = 0
       and then Ext_At'First = 0 and then Ext_Len'First = 0 and then SR1'First = 0 and then Lens1'First = 0
       and then Heap_Dev1'First = 0 and then B1'First = 0 and then SR2'First = 0 and then Lens2'First = 0
       and then Heap_Dev2'First = 0 and then B2'First = 0 and then Bodies_Encode
               (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev1, SR1, Lens1, B1)
       and then Bodies_Encode
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev2, SR2, Lens2, B2)
       and then Typed_Agree (Sections, Ext_Len, SR1, Lens1, B1, SR2, Lens2, B2),
     Post => Bodies_Agree (Sections, SR1, Lens1, B1, SR2, Lens2, B2);

   procedure Sources_At
     (Sections : Section_Array; SR1 : U32_Array; Lens1 : U32_Array; B1 : Byte_Array; SR2 : U32_Array; Lens2 : U32_Array; B2 : Byte_Array;
      Src_At   : in out U32_Array)
   with
     Pre  => Sections'First = 0 and then SR1'First = 0 and then Lens1'First = 0 and then B1'First = 0
       and then SR2'First = 0 and then Lens2'First = 0 and then B2'First = 0 and then Src_At'First = 0
       and then Bodies_Agree (Sections, SR1, Lens1, B1, SR2, Lens2, B2) and then Src_At'Length = Sections'Length
       and then (for all R in Sections'Range => SR1 (R) = SR2 (R)),
     Post => Bodies_At (Sections, SR1, Lens1, B1, Src_At, B1) and then Bodies_At (Sections, SR2, Lens2, B1, Src_At, B2);

   procedure Document_Determined
     (File       : Rows.File_Row;
      Sections   : Section_Array;
      Devs       : Deviation_Array;
      Pool       : Byte_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Items      : Item_Array;
      Opaques    : Opaque_Array;
      Ext        : Byte_Array;
      Ext_At     : U32_Array;
      Ext_Len    : U32_Array;
      Files1     : File_Devs;
      Gap1       : U32_Array;
      W8_1       : U32_Array;
      W16_1      : U32_Array;
      Order1     : U32_Array;
      By_Name1   : U32_Array;
      Firsts1    : U32_Array;
      SR1        : U32_Array;
      Lens1      : U32_Array;
      Off1       : U32_Array;
      F1         : Frame;
      Heap_Dev1  : U32_Array;
      B1         : Byte_Array;
      Files2     : File_Devs;
      Gap2       : U32_Array;
      W8_2       : U32_Array;
      W16_2      : U32_Array;
      Order2     : U32_Array;
      By_Name2   : U32_Array;
      Firsts2    : U32_Array;
      SR2        : U32_Array;
      Lens2      : U32_Array;
      Off2       : U32_Array;
      F2         : Frame;
      Heap_Dev2  : U32_Array;
      B2         : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Heaps'First = 0
       and then Records'First = 0 and then Items'First = 0 and then Opaques'First = 0 and then Ext'First = 0
       and then Ext_At'First = 0 and then Ext_Len'First = 0 and then Gap1'First = 0 and then W8_1'First = 0
       and then W16_1'First = 0 and then Order1'First = 0 and then By_Name1'First = 0 and then Firsts1'First = 0
       and then SR1'First = 0 and then Lens1'First = 0 and then Off1'First = 0 and then Heap_Dev1'First = 0
       and then B1'First = 0 and then Gap2'First = 0 and then W8_2'First = 0 and then W16_2'First = 0
       and then Order2'First = 0 and then By_Name2'First = 0 and then Firsts2'First = 0 and then SR2'First = 0
       and then Lens2'First = 0 and then Off2'First = 0 and then Heap_Dev2'First = 0 and then B2'First = 0
       and then Container_Encodes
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
