package body Lw.Constant_Codes is

   Single_Sign : constant := 2 ** 31;
   Fraction_Bits : constant := 23;
   Single_Fraction : constant := 2 ** Fraction_Bits;
   Single_Exponents : constant := 2 ** 8;
   Single_Infinite : constant := Single_Exponents - 1;
   Single_Quiet : constant := 2 ** 22;
   Fraction_Shift : constant := 2 ** 29;
   Exponent_Shift : constant := 2 ** 52;
   Sign_Shift : constant := 2 ** 63;
   Bias_Gap : constant := 1023 - 127;
   Subnormal_Exponent : constant := Bias_Gap + 1;

   function Widened (Bits : U32) return F64_Bits is
      S : constant F64_Bits := F64_Bits (Bits / Single_Sign) * Sign_Shift;
      E : constant U32 := (Bits / Single_Fraction) mod Single_Exponents;
      M : U32 := Bits mod Single_Fraction;
      K : U32 := 0;
   begin
      if E = Single_Infinite then
         if M = 0 then
            return S or Exponent_Mask;
         end if;
         return S or Exponent_Mask or F64_Bits (M or Single_Quiet) * Fraction_Shift;
      end if;
      if E /= 0 then
         return S or F64_Bits (E + Bias_Gap) * Exponent_Shift or F64_Bits (M) * Fraction_Shift;
      end if;
      if M = 0 then
         return S;
      end if;
      while M < Single_Fraction and then K < Fraction_Bits loop
         pragma Loop_Invariant (M in 1 .. Single_Fraction - 1);
         pragma Loop_Variant (Increases => M);
         M := M * 2;
         K := K + 1;
      end loop;
      return S or F64_Bits (Subnormal_Exponent - K) * Exponent_Shift
        or F64_Bits (M - Single_Fraction) * Fraction_Shift;
   end Widened;

end Lw.Constant_Codes;
