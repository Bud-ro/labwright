with Lw; use Lw;

package Checks is

   Inconsistent : exception;

   Column_Sum : U64 := 0;

   procedure Check_Doc (Doc : Bytes);

end Checks;
