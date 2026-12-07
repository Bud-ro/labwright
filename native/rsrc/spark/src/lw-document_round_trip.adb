with Lw.Heap_Shift;

package body Lw.Document_Round_Trip is

   procedure Extends_Trans
     (Devs1 : Deviation_Array; Pool1 : Byte_Array; Devs2 : Deviation_Array; Pool2 : Byte_Array; Devs3 : Deviation_Array;
      Pool3 : Byte_Array)
   is
      pragma Unreferenced (Pool2);
   begin
      pragma Assert (for all D in Devs1'Range => Devs3 (D) = Devs1 (D));
      pragma Assert
        (for all D in Big (Devs1'Length) .. Big (Devs3'Length) - 1 =>
           (if D < Devs2'Length then Devs3 (D) = Devs2 (D)));
      pragma Assert (for all I in Pool1'Range => Pool3 (I) = Pool1 (I));
   end Extends_Trans;

   procedure Appends_Extend
     (Devs1 : Deviation_Array; Pool1 : Byte_Array; Devs2 : Deviation_Array; Pool2 : Byte_Array; R : Deviation_Rule)
   is
      pragma Unreferenced (Pool1, Pool2);
   begin
      pragma Assert (Is_Rule (Code (R)) and then Of_Code (Code (R)) = R);
      pragma Assert
        (for all D in Big (Devs1'Length) .. Big (Devs2'Length) - 1 => not Container_Rule (Devs2 (D).Rule));
   end Appends_Extend;

   procedure Frame_Extends
     (Devs1 : Deviation_Array; Count1 : Big; Pool1 : Byte_Array; Len1 : Big; Devs2 : Deviation_Array; Count2 : Big;
      Pool2 : Byte_Array; Len2 : Big)
   is
   begin
      Appends_Extend
        (Devs1 (0 .. Count1 - 1), Pool1 (0 .. Len1 - 1), Devs2 (0 .. Count2 - 1), Pool2 (0 .. Len2 - 1), Heap_Length);
   end Frame_Extends;

   procedure Convert_Extends
     (Devs1 : Deviation_Array; Count1 : Big; Devs2 : Deviation_Array; Count2 : Big; Pool : Byte_Array; Len : Big)
   is
   begin
      Appends_Extend
        (Devs1 (0 .. Count1 - 1), Pool (0 .. Len - 1), Devs2 (0 .. Count2 - 1), Pool (0 .. Len - 1), Type_Length);
   end Convert_Extends;

   procedure Heap_Read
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
      Lens     : U32_Array;
      R        : Big;
      Content  : Byte_Array;
      X        : Byte_Array)
   is
      pragma Unreferenced (Opaques, Ext, Ext_At, Ext_Len, Lens);
      H : constant Big := Big (Sections (R).Head);
   begin
      pragma Assert (for all I in Big range 0 .. Content'Length - 1 => Content (0 + I) = X (Slot (SR, R) + I));
      pragma Assert (Same (Content, 0, X, Slot (SR, R), Content'Length));
      Lw.Heap_Shift.Heap_Shift
        (Records, Big (Heaps (H).Records_First), Big (Heaps (H).Records_First) + Big (Heaps (H).Records_Count), Items,
         Pool, Heap_Dev (H) /= None, Dev_Span (Devs, Heap_Dev (H)), Heaps (H).Tail, Content, 0, X, Slot (SR, R),
         Content'Length);
   end Heap_Read;

   procedure Round_Trip
     (File          : Rows.File_Row;
      Read_Sections : Section_Array;
      Read_Devs     : Deviation_Array;
      Read_Pool     : Byte_Array;
      Read_Files    : File_Devs;
      Read_Gap      : U32_Array;
      Read_W8       : U32_Array;
      Read_W16      : U32_Array;
      Read_Order    : U32_Array;
      Read_Names    : U32_Array;
      Read_Firsts   : U32_Array;
      Read_Rels     : U32_Array;
      Stored_Len    : U32_Array;
      Read_Off      : U32_Array;
      Read_Frame    : Frame;
      Read_Heap_Dev : U32_Array;
      X             : Byte_Array;
      Sections      : Section_Array;
      Devs          : Deviation_Array;
      Pool          : Byte_Array;
      Heaps         : Heap_Array;
      Records       : Record_Array;
      Items         : Item_Array;
      Opaques       : Opaque_Array;
      Ext           : Byte_Array;
      Ext_At        : U32_Array;
      Ext_Len       : U32_Array;
      Files         : File_Devs;
      Gap           : U32_Array;
      W8            : U32_Array;
      W16           : U32_Array;
      Order         : U32_Array;
      By_Name       : U32_Array;
      Firsts        : U32_Array;
      Sec_Rels      : U32_Array;
      Payloads      : U32_Array;
      Off           : U32_Array;
      F             : Frame;
      Heap_Dev      : U32_Array;
      Y             : Byte_Array)
   is
   begin
      Lw.Container_Extended.Container_Extended
        (File, Read_Sections, Read_Devs, Read_Pool, Devs, Pool, Read_Files, Read_Gap, Read_W8, Read_W16, Read_Order,
         Read_Names, Read_Firsts, Read_Rels, Stored_Len, Read_Off, Read_Frame, X);
      Lw.Container_Relabel.Container_Relabel
        (File, Read_Sections, Sections, Devs, Pool, Read_Files, Read_Gap, Read_W8, Read_W16, Read_Order, Read_Names,
         Read_Firsts, Read_Rels, Stored_Len, Read_Off, Read_Frame, X);
      Lw.Document_Determined.Document_Determined
        (File, Sections, Devs, Pool, Heaps, Records, Items, Opaques, Ext, Ext_At, Ext_Len, Read_Files, Read_Gap,
         Read_W8, Read_W16, Read_Order, Read_Names, Read_Firsts, Read_Rels, Stored_Len, Read_Off, Read_Frame,
         Read_Heap_Dev, X, Files, Gap, W8, W16, Order, By_Name, Firsts, Sec_Rels, Payloads, Off, F, Heap_Dev, Y);
   end Round_Trip;

end Lw.Document_Round_Trip;
