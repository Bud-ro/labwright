package body Lw.Document_Spec is

   function Body_Image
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
      B        : Bytes) return Boolean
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
