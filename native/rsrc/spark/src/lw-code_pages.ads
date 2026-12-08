package Lw.Code_Pages with
  Pure,
  Always_Terminates
is

   Source : constant String :=
     "https://encoding.spec.whatwg.org/"
     & " index-jis0208.txt (2024-09-18, cbaa91f3deb7d0841faf5c33041fc15a285da0e87e64ab802c4bf04b7c4da861)"
     & " index-gb18030.txt (2024-09-18, ff1c9a923b5d24f9761b3a2de2c0f07b395f9f6f36519508944de4f0415be81c)"
     & " index-big5.txt (2024-09-18, 8dfc771062e7be0810919082c2c06baa2236147909e0ecc235b1cb9ad782ac82)"
     & " index-euc-kr.txt (2024-09-18, 1d97134cbf187263585bc8f593ca4196654ed4c7a673f5672eaad4f5d9fdc4ba)"
     & " index-windows-1252.txt (2024-09-18, e56d49d9176e9a412283cf29ac9bd613f5620462f2a080a84eceaf974cfa18b7)";

   type Page is (Shift_Jis_Page, Gbk_Page, Big5_Page, Euc_Kr_Page, Windows_1252_Page);

   Big5_First : constant := 5_024;

   function First_Of (P : Page) return Natural is (if P = Big5_Page then Big5_First else 0);

   function Count_Of (P : Page) return Natural is
     (case P is
        when Shift_Jis_Page         => 11_280,
        when Gbk_Page | Euc_Kr_Page => 23_940,
        when Big5_Page              => 13_973,
        when Windows_1252_Page      => 128);

   function At_Of (P : Page) return Natural is
     (case P is
        when Shift_Jis_Page    => 0,
        when Gbk_Page          => Count_Of (Shift_Jis_Page),
        when Big5_Page         => Count_Of (Shift_Jis_Page) + Count_Of (Gbk_Page),
        when Euc_Kr_Page       => Count_Of (Shift_Jis_Page) + Count_Of (Gbk_Page) + Count_Of (Big5_Page),
        when Windows_1252_Page =>
          Count_Of (Shift_Jis_Page) + Count_Of (Gbk_Page) + Count_Of (Big5_Page) + Count_Of (Euc_Kr_Page));

   Word_Count : constant := 73_261;

   function Wide_Code_Point (P : Page; Pointer : Natural) return U32 is
     (if P /= Big5_Page then 0
      else (case Pointer is
              when 11_205 => 16#2_00CC#,
              when 11_207 => 16#2_008A#,
              when 11_213 => 16#2_7607#,
              when others => 0));

   type Page_Words is array (Index range <>) of U16;

   subtype Page_Table is Page_Words (0 .. Word_Count - 1);

   function Whole (Table : Page_Words) return Boolean is (Table'First = 0 and then Table'Length = Word_Count);

   Stream_Len : constant := 52_453;

   Planes_Len : constant := 2 * Word_Count;

   procedure Decode (Into : out Byte_Array; Ok : out Boolean) with
     Pre => Into'First = 0 and then Into'Length = Stream_Len;

   procedure Unplane (Planes : Byte_Array; Into : out Page_Table) with
     Pre => Planes'First = 0 and then Planes'Length = Planes_Len;

end Lw.Code_Pages;
