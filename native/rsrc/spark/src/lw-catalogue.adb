package body Lw.Catalogue is

   procedure Counts (Into : in out U32_Array) is
   begin
      for T in Catalogue_Table loop
         Into (Slot (T)) := U32 (Row_Count (T));
      end loop;
      Into (Pool_Slot) := Pool_Len;
   end Counts;

   procedure Fill
     (Tag_Into                : out Tag_Block;
      Class_Into              : out Class_Block;
      Attribute_Into          : out Attribute_Block;
      Type_Code_Into          : out Type_Code_Block;
      Link_Kind_Into          : out Link_Kind_Block;
      Refnum_Kind_Into        : out Refnum_Kind_Block;
      Measure_Flavour_Into    : out Measure_Flavour_Block;
      Primitive_Into          : out Primitive_Block;
      Primitive_Terminal_Into : out Primitive_Terminal_Block;
      Rule_Into               : out Rule_Block;
      Enum_Into               : out Enum_Block)
   is
   begin
      Tag_Into := Tag_Rows;
      Class_Into := Class_Rows;
      Attribute_Into := Attribute_Rows;
      Type_Code_Into := Type_Code_Rows;
      Link_Kind_Into := Link_Kind_Rows;
      Refnum_Kind_Into := Refnum_Kind_Rows;
      Measure_Flavour_Into := Measure_Flavour_Rows;
      Primitive_Into := Primitive_Rows;
      Primitive_Terminal_Into := Primitive_Terminal_Rows;
      Rule_Into := Rule_Rows;
      Enum_Into := Enum_Rows;
   end Fill;

   procedure Fill_Pool (Pool : in out Pool_Block) is
   begin
      for I in Pool_Text'Range loop
         Pool (Big (I) - 1) := Character'Pos (Pool_Text (I));
      end loop;
   end Fill_Pool;

end Lw.Catalogue;
