package body Lw.Document_Spec is

   function Body_Image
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
      B        : Byte_Array) return Boolean
   is
   begin
      return (if Ext_Len (R) /= None then
               Payloads (R) = Ext_Len (R)
               and then Fits (Ext'Length, Big (Ext_At (R)), Big (Ext_Len (R)))
               and then Fits (B'Length, Slot (SR, R), Big (Ext_Len (R)))
               and then Same (B, Slot (SR, R), Ext, Big (Ext_At (R)), Big (Ext_Len (R)))
             elsif Sections (R).Body_Table = Code (T_Heap) then
               Big (Sections (R).Head) < Heaps'Length and then Big (Sections (R).Head) < Heap_Dev'Length
               and then Heap_Image
                          (Heaps (Big (Sections (R).Head)), Records, Items, Devs, Pool, Heap_Dev (Big (Sections (R).Head)), B,
                           Slot (SR, R), Big (Payloads (R)))
             elsif Is_Typed (Sections (R).Body_Table) then True
             else
               Big (Sections (R).Head) < Opaques'Length
               and then Payloads (R) = Opaques (Big (Sections (R).Head)).Content.Len
               and then Fits (Pool'Length, Big (Opaques (Big (Sections (R).Head)).Content.First), Big (Payloads (R)))
               and then Fits (B'Length, Slot (SR, R), Big (Payloads (R)))
               and then Same (B, Slot (SR, R), Pool, Big (Opaques (Big (Sections (R).Head)).Content.First), Big (Payloads (R))));
   end Body_Image;

end Lw.Document_Spec;
